---
name: rust-dev
description: Write, refactor, configure, and review Rust crates and Cargo workspaces. Covers Google Rust Style Guide conventions (imports, call-site qualification, borrowed parameter signatures, visibility, and Google-style comments and Rustdoc), forbidding unsafe by default while using safe nightly Rust features, atomic module and workspace layout, dependency selection, nightly Cargo/rustfmt/Clippy/devenv configuration, optional crate2nix packaging, and verification gates. Use when creating, editing, reorganizing, configuring, or reviewing Rust code, Cargo manifests, lints, build scripts, or Rust CI.
---

# Rust dev

## Precedence

- A repository's documented or consistently followed conventions and upstream PR norms take precedence over this skill.
- Otherwise follow the [Google Rust Style Guide](https://google.github.io/styleguide/rustguide.html). Where Google's Rust rules differ from general or other-language conventions, Google's Rust rules take precedence (for example, `const` and `static` items use `SCREAMING_SNAKE_CASE`, and all Rust comments and doc comments follow Google Rust Style).
- External contracts keep their required spelling and location: FFI symbols, `serde` wire and config fields, CLI flags, environment variables, and tool-mandated entry points.
- This skill overrides generic Rust examples in general refactoring skills (for example, keep production `.unwrap()` banned even where `refactor-for-simplicity` suggests plain `unwrap()` on invariants).

## Imports, types, and APIs

- Import types (`struct`, `enum`, type aliases) and traits directly into scope. For free functions, import their parent module and qualify call sites (`fs::read_to_string`, `env::var`, `mem::take`, `process::exit`) instead of importing bare functions. On nightly, enforce local qualification with `-Z crate-attr=feature(unqualified_local_imports)` and `-W unqualified-local-imports`.
- Avoid glob imports (`wildcard_imports`, `enum_glob_use`) outside `use super::*;` in unit test modules or explicit preludes.
- Accept the most general borrowed form for read-only parameters: `&str` over `&String`, `&[T]` over `&Vec<T>`, `&Path` over `&PathBuf`, `&T` over `&Box<T>`, and `Option<&T>` over `&Option<T>` (`clippy::ref_option`).
- Keep visibility tight: avoid `pub` on internal items that do not cross a crate boundary and never expose types reachable only through private modules (`unreachable_pub`, `unnameable_types`). Set `clippy::redundant_pub_crate = "allow"` so crate-internal items in private modules do not conflict with `unreachable_pub`.
- Use typed errors (`thiserror`) at library and subsystem boundaries; top-level application layers may use `thiserror` or `anyhow` to fit the crate. Ban `.unwrap()`, `dbg!()`, `todo!()`, and `unimplemented!()` in production code; reserve `.expect("...")` for branches guaranteed by internal invariants and state that invariant in the message. Allow `unwrap`, `expect`, and `print` in tests via `clippy.toml`.
- Prefer `#[expect(lint, reason = "...")]` over `#[allow(...)]` when a lint suppression is justified (`allow_attributes`, `allow_attributes_without_reason`).

## Comments and Rustdoc

- Follow the [Google Rust Style Guide](https://google.github.io/styleguide/rustguide.html) for both documentation comments and ordinary comments, using standard capitalization and punctuation (including trailing periods).
- Document crates and modules with `//!` and public or `missing_docs`-checked items with `///` Markdown doc comments; use `//` for implementation notes.
- Omit comments and doc comments that merely restate a name or signature (suppress `missing_docs` with `#[expect]` only where Google's guide permits self-explanatory items, or write concise behavioral docs). Document `# Errors`, `# Panics` whenever malformed input can panic, `# Safety`, and non-obvious invariants.

## Safety and unsafe

- Default every crate to `#![forbid(unsafe_code)]` (or `unsafe_code = "forbid"` in `[lints.rust]` / `[workspace.lints.rust]`). Use safe nightly compiler and standard-library features (such as portable `std::simd` or newer `core`/`std` APIs) for performance instead of `unsafe`.
- Permit `unsafe` only when FFI bindings, `cdylib` host ABIs, or low-level OS calls cannot avoid it. In those crates, deny `unsafe_op_in_unsafe_fn`, `missing_unsafe_on_extern`, `unsafe_attr_outside_unsafe`, and `undocumented_unsafe_blocks`, warn on `multiple_unsafe_ops_per_block` and `ffi_unwind_calls`, isolate one unsafe operation per `unsafe` block, document `# Safety` requirements on unsafe definitions, and explain why the invariants hold in `// SAFETY: ...` at every call site.

## Modules and workspaces

- Split independent domain boundaries into Cargo workspace members (`crates/*`) using the latest Cargo resolver and Rust edition supported by the toolchain, inheriting shared metadata, dependency versions, and lint tables from `[workspace.package]`, `[workspace.dependencies]`, and `[workspace.lints]`.
- Group submodules into folders by responsibility instead of growing monolithic files or keeping a flat directory of unrelated sibling modules in `src/`. Move shared helpers into dedicated modules rather than duplicating them across submodules, and delete dead code instead of silencing warnings.
- Use Cargo's double-colon instruction syntax (`cargo::rerun-if-changed=...`, `cargo::rustc-cfg=...`) in `build.rs`.

## Dependencies

- Search the Rust ecosystem for actively maintained crates on their latest major release rather than hand-rolling general-purpose utilities or depending on archived, unmaintained, or outdated-major crates. Verify protocol, platform, and semantic fit before adding a dependency.
- Trim dependency trees by setting `default-features = false` on feature-heavy crates and enabling only needed features. Prefer pure-Rust backends (such as `rustls` over OpenSSL) unless native libraries are required.

## Toolchain, configuration, and packaging

- Default to the `nightly` Rust toolchain unless constrained by a host target (such as a WASM extension ABI) or an explicit upstream MSRV policy.
- Set up `devenv.nix` using the `devenv` skill and `~/repos/mzwing/nix-config/environments/rust/devenv.nix`: set `channel = "nightly"` with `rustc`, `cargo`, `clippy`, `rustfmt`, `rust-analyzer`, and `rust-src`, gate `cranelift.enable` and `mold.enable` on `pkgs.stdenv.hostPlatform.isLinux`, include `cargo-nextest`, `cargo-pretty`, `crate2nix`, and `sccache` in `packages`, and enable `rustfmt` and `clippy` git-hooks (excluding `^Cargo\.nix$` from `alejandra`). Do not set `env.RUSTC_WRAPPER = "sccache"` by default (to avoid daemon socket failures in sandboxed agent shells and wasted double-writes in CI); unsandboxed multi-worktree remote builds can opt in per command with `RUSTC_WRAPPER=sccache CARGO_INCREMENTAL=0`.
- Copy and adapt the default `Cargo.toml` profiles and lints, `rustfmt.toml`, `clippy.toml`, and `.cargo/config.toml` templates from [references/configs.md](references/configs.md). Enable the full nightly `.cargo/config.toml` optimizations in own projects; keep only portable settings (or follow upstream) when submitting upstream PRs or building under constrained host toolchains.
- Maintain `Cargo.nix` (`crate2nix generate`), `package.nix`, and `flake.nix` only when the repository already has a Nix flake or when Nix packaging is explicitly requested, using the `package.nix` pattern in [references/configs.md](references/configs.md).

## Verification

- Run builds and checks in the approved workspace per global rules. Require zero errors and zero unjustified warnings across:
  1. `cargo fmt --all --check`
  2. `cargo clippy --workspace --all-targets --locked -- -D warnings -Z "crate-attr=feature(strict_provenance_lints, non_exhaustive_omitted_patterns_lint, unqualified_local_imports, must_not_suspend)" -W implicit-provenance-casts -W non-exhaustive-omitted-patterns -W unqualified-local-imports -W must-not-suspend` (omit the `-Z` and nightly-only `-W` flags only when pinned to stable)
  3. `RUSTDOCFLAGS="-D warnings" cargo doc --workspace --no-deps --document-private-items --locked`
  4. `rust-analyzer` static diagnostics across workspace targets
  5. `cargo nextest run --workspace --locked` for fast parallel per-process test execution during debugging and verification (paired with `cargo test --workspace --doc --locked` when doctests exist, since `nextest` skips doctests), or `cargo test --workspace --locked` when `cargo-nextest` is unavailable
  6. When the repository tracks `Cargo.nix` and `flake.nix`: `crate2nix generate && git diff --exit-code Cargo.nix` and `nix flake check`
- In GitHub Actions, use the latest major versions of actions, run Linux and macOS checks via `devenv shell -- bash -eo pipefail {0}`, and run Windows checks with `dtolnay/rust-toolchain@nightly` (`clippy, rustfmt`).
