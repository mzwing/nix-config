import binascii
import io
import struct
import sys
import zipfile
import zlib
from pathlib import Path

TARGET_FUNC = b"github.com/yetone/magpie/internal/provider.Provider.ExposedOf"
JS_TARGET = ".slice(0, draft.free ? 1e9 : 24)"
JS_REPLACEMENT = ".slice(0, 1e9)"

SectionMap = dict[str, tuple[int, int, int]]

ELF_ARCHS = {0x3E: "x86_64", 0xB7: "aarch64"}
MACHO_ARCHS = {0x01000007: "x86_64", 0x0100000C: "aarch64"}

CAP_SPECS: dict[str, tuple[bytes, bytes, bytes, range]] = {
    "aarch64": (
        b"\xe1\x07\x7d\xb2",  # orr x1, xzr, #0x18
        b"\x1f\x20\x03\xd5",  # nop
        b"\xc0\x03\x5f\xd6",  # ret
        range(12, 28, 4),
    ),
    "x86_64": (
        b"\xbb\x18\x00\x00\x00",  # mov $0x18, %ebx
        b"\x90" * 5,
        b"\x5d\xc3",  # pop %rbp; ret
        range(8, 24),
    ),
}


def _elf_sections(data: bytes | bytearray) -> tuple[str, SectionMap]:
    arch = ELF_ARCHS[struct.unpack_from("<H", data, 18)[0]]
    e_shoff = struct.unpack_from("<Q", data, 40)[0]
    e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<HHH", data, 58)
    shstr_off, shstr_size = struct.unpack_from(
        "<QQ", data, e_shoff + e_shstrndx * e_shentsize + 24
    )
    shstr = bytes(data[shstr_off : shstr_off + shstr_size])
    secs: SectionMap = {}
    for i in range(e_shnum):
        sh = data[e_shoff + i * e_shentsize : e_shoff + (i + 1) * e_shentsize]
        sh_name, _, _, sh_addr, sh_offset, sh_size = struct.unpack_from(
            "<IIQQQQ", sh, 0
        )
        name = shstr[sh_name : shstr.find(b"\x00", sh_name)].decode("ascii", "replace")
        secs[name] = (sh_addr, sh_offset, sh_size)
    return arch, secs


def _macho_sections(data: bytes | bytearray) -> tuple[str, SectionMap]:
    arch = MACHO_ARCHS[struct.unpack_from("<I", data, 4)[0]]
    ncmds = struct.unpack_from("<I", data, 16)[0]
    off = 32
    secs: SectionMap = {}
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmd == 0x19:
            nsects = struct.unpack_from("<I", data, off + 64)[0]
            soff = off + 72
            for _ in range(nsects):
                sectname, _, saddr, ssize, sfoff = struct.unpack_from(
                    "<16s16sQQI", data, soff
                )
                name = sectname.split(b"\x00", 1)[0].decode("ascii", "replace")
                secs[name] = (saddr, sfoff, ssize)
                soff += 80
        off += cmdsize
    return arch, secs


def find_exposed_of_range(data: bytes | bytearray) -> tuple[str, int, int]:
    if data[:4] == b"\x7fELF":
        arch, secs = _elf_sections(data)
        text_name, pcln_name = ".text", ".gopclntab"
    elif data[:4] == b"\xcf\xfa\xed\xfe":
        arch, secs = _macho_sections(data)
        text_name, pcln_name = "__text", "__gopclntab"
    else:
        raise RuntimeError("unsupported binary format")

    text_addr, text_off, _ = secs[text_name]
    _, pcln_off, pcln_size = secs[pcln_name]
    tab = bytes(data[pcln_off : pcln_off + pcln_size])
    magic, pad, _, ptr_size = struct.unpack_from("<IHBB", tab, 0)
    if magic not in (0xFFFFFFF0, 0xFFFFFFF1) or pad != 0 or ptr_size != 8:
        raise RuntimeError(f"unsupported gopclntab header: {hex(magic)}")

    nfunc, _, text_start, funcname_off, _, _, _, pcln_off_rel = struct.unpack_from(
        "<QQQQQQQQ", tab, 8
    )
    base_off = text_off + (text_start - text_addr if text_start else 0)
    ftab = tab[pcln_off_rel:]
    names = tab[funcname_off:]
    for i in range(nfunc):
        entry_off, info_off = struct.unpack_from("<II", ftab, i * 8)
        name_off = struct.unpack_from("<i", ftab, info_off + 4)[0]
        if names[name_off : names.find(b"\x00", name_off)] == TARGET_FUNC:
            next_off = struct.unpack_from("<I", ftab, (i + 1) * 8)[0]
            return arch, base_off + entry_off, base_off + next_off
    raise RuntimeError("Provider.ExposedOf not found in gopclntab")


def patch_exposed_of(buf: bytearray) -> None:
    arch, start, end = find_exposed_of_range(buf)
    code = bytes(buf[start:end])
    cap_insn, nop_insn, ret_tail, ep_lengths = CAP_SPECS[arch]

    hits: list[int] = []
    pos = 0
    while (idx := code.find(cap_insn, pos)) != -1:
        # Provider.ExposedOf compiles into two identical return epilogues around setting len = 24
        for ep_len in ep_lengths:
            if idx >= ep_len and idx + len(cap_insn) + ep_len <= len(code):
                ep1 = code[idx - ep_len : idx]
                ep2 = code[idx + len(cap_insn) : idx + len(cap_insn) + ep_len]
                if ep1 == ep2 and ep1.endswith(ret_tail):
                    hits.append(idx)
                    break
        pos = idx + 1

    if len(hits) != 1:
        raise RuntimeError(
            f"expected 1 ExposedOf 24-cap site on {arch}, got {len(hits)}"
        )
    off = start + hits[0]
    buf[off : off + len(cap_insn)] = nop_insn


def find_assets_zip(data: bytes | bytearray) -> tuple[int, int]:
    # Scan backwards and validate headers because Mach-O signatures sit past .rodata
    end_bound = len(data)
    while (eocd_off := data.rfind(b"PK\x05\x06", 0, end_bound)) != -1:
        if eocd_off + 22 <= len(data):
            (
                disk_no,
                cd_disk,
                disk_entries,
                total_entries,
                cd_size,
                cd_offset,
                comment_len,
            ) = struct.unpack_from("<HHHHIIH", data, eocd_off + 4)
            cd_start = eocd_off - cd_size
            zip_start = cd_start - cd_offset
            zip_end = eocd_off + 22 + comment_len
            if (
                disk_no == 0
                and cd_disk == 0
                and disk_entries == total_entries > 0
                and 0 <= zip_start < cd_start < eocd_off
                and zip_end <= len(data)
                and data[zip_start : zip_start + 4] == b"PK\x03\x04"
                and data[cd_start : cd_start + 4] == b"PK\x01\x02"
            ):
                return zip_start, zip_end
        end_bound = eocd_off
    raise RuntimeError("embedded assets.zip not found")


def patch_assets_zip(buf: bytearray) -> None:
    zip_start, zip_end = find_assets_zip(buf)
    old_zip = bytes(buf[zip_start:zip_end])
    zin = zipfile.ZipFile(io.BytesIO(old_zip), "r")
    entries = zin.infolist()

    local_parts: list[bytes] = []
    cd_parts: list[bytes] = []
    local_offset = 0
    patched_app_js = False

    for info in entries:
        fname_bytes = info.filename.encode("utf-8")
        if info.filename == "assets/app.js":
            text = zin.read(info.filename).decode("utf-8")
            if text.count(JS_TARGET) != 1:
                raise RuntimeError(
                    f"expected 1 {JS_TARGET!r} in app.js, got {text.count(JS_TARGET)}"
                )
            uncompressed = text.replace(JS_TARGET, JS_REPLACEMENT).encode("utf-8")
            crc = binascii.crc32(uncompressed) & 0xFFFFFFFF
            comp = zlib.compressobj(9, zlib.DEFLATED, -15)
            compressed = comp.compress(uncompressed) + comp.flush()
            method = zipfile.ZIP_DEFLATED
            file_size = len(uncompressed)
            patched_app_js = True
        else:
            _, _, _, method, _, _, _, _, _, fn_len, ex_len = struct.unpack_from(
                "<4sHHHHHIIIHH", old_zip, info.header_offset
            )
            data_off = info.header_offset + 30 + fn_len + ex_len
            compressed = old_zip[data_off : data_off + info.compress_size]
            crc = info.CRC
            file_size = info.file_size

        comp_size = len(compressed)
        lh = struct.pack(
            "<4sHHHHHIIIHH",
            b"PK\x03\x04",
            20,
            0x0800,
            method,
            0,
            0,
            crc,
            comp_size,
            file_size,
            len(fname_bytes),
            0,
        )
        cd = struct.pack(
            "<4sHHHHHHIIIHHHHHII",
            b"PK\x01\x02",
            20,
            20,
            0x0800,
            method,
            0,
            0,
            crc,
            comp_size,
            file_size,
            len(fname_bytes),
            0,
            0,
            0,
            0,
            info.external_attr,
            local_offset,
        )
        local_parts.extend((lh, fname_bytes, compressed))
        cd_parts.extend((cd, fname_bytes))
        local_offset += len(lh) + len(fname_bytes) + comp_size

    if not patched_app_js:
        raise RuntimeError("assets/app.js not found in embedded assets.zip")

    cd_blob = b"".join(cd_parts)
    # Match compiled-in assetsZip slice length via EOCD comment padding
    pad_len = len(old_zip) - (local_offset + len(cd_blob) + 22)
    if not 0 <= pad_len <= 0xFFFF:
        raise RuntimeError(f"unexpected zip size delta: pad_len={pad_len}")

    eocd_rec = struct.pack(
        "<4sHHHHIIH",
        b"PK\x05\x06",
        0,
        0,
        len(entries),
        len(entries),
        len(cd_blob),
        local_offset,
        pad_len,
    )
    new_zip = b"".join(local_parts) + cd_blob + eocd_rec + (b"\x00" * pad_len)
    if len(new_zip) != len(old_zip):
        raise RuntimeError("repacked zip length mismatch")
    if zipfile.ZipFile(io.BytesIO(new_zip), "r").testzip() is not None:
        raise RuntimeError("repacked zip CRC check failed")
    buf[zip_start:zip_end] = new_zip


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(f"usage: {argv[0]} <magpie-binary>", file=sys.stderr)
        return 2
    path = Path(argv[1])
    buf = bytearray(path.read_bytes())
    patch_exposed_of(buf)
    patch_assets_zip(buf)
    path.write_bytes(buf)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
