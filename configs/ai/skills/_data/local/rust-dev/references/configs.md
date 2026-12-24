# Rust configuration templates

Copy and adapt these templates to match single-crate (`[lints.*]`) or workspace (`[workspace.lints.*]`) manifests. For crates that require `unsafe` (FFI, `cdylib`, or low-level OS calls), drop `unsafe_code = "forbid"` from that crate only and keep the remaining unsafe lints enabled.

## `Cargo.toml` profiles and lints

```toml
[profile.dev]
debug = "line-tables-only"

[profile.release]
codegen-units = 1
lto = true
strip = "symbols"
# Add panic = "abort" for standalone CLI binaries when unwinding is unused

[workspace.lints.rust]
ambiguous_negative_literals = "warn"
closure_returning_async_block = "warn"
deref_into_dyn_supertrait = "warn"
ffi_unwind_calls = "warn"
future_incompatible = { level = "warn", priority = -1 }
let_underscore = { level = "warn", priority = -1 }
linker_info = "warn"
macro_use_extern_crate = "warn"
meta_variable_misuse = "warn"
missing_abi = "warn"
missing_copy_implementations = "warn"
missing_debug_implementations = "warn"
missing_docs = "warn"
missing_unsafe_on_extern = "deny"
non_ascii_idents = "deny"
nonstandard_style = { level = "warn", priority = -1 }
redundant_imports = "warn"
redundant_lifetimes = "warn"
refining_impl_trait = { level = "warn", priority = -1 }
rust_2018_idioms = { level = "warn", priority = -1 }
rust_2024_compatibility = { level = "warn", priority = -1 }
single_use_lifetimes = "warn"
trivial_casts = "warn"
trivial_numeric_casts = "warn"
unit_bindings = "warn"
unnameable_types = "warn"
unreachable_pub = "warn"
unsafe_attr_outside_unsafe = "deny"
unsafe_code = "forbid"
unsafe_op_in_unsafe_fn = "deny"
unused = { level = "warn", priority = -1 }
unused_crate_dependencies = "warn"
unused_import_braces = "warn"
unused_lifetimes = "warn"
unused_macro_rules = "warn"
unused_qualifications = "warn"

[workspace.lints.rustdoc]
all = { level = "warn", priority = -1 }

[workspace.lints.clippy]
cargo = { level = "warn", priority = -1 }
nursery = { level = "warn", priority = -1 }
pedantic = { level = "warn", priority = -1 }
allow_attributes = "warn"
allow_attributes_without_reason = "warn"
as_pointer_underscore = "warn"
as_underscore = "warn"
assertions_on_result_states = "warn"
clone_on_ref_ptr = "warn"
dbg_macro = "warn"
deref_by_slicing = "warn"
empty_drop = "warn"
empty_enum_variants_with_brackets = "warn"
empty_structs_with_brackets = "warn"
enum_glob_use = "warn"
lossy_float_literal = "warn"
mem_forget = "warn"
missing_assert_message = "warn"
multiple_unsafe_ops_per_block = "warn"
mutex_atomic = "warn"
needless_for_each = "warn"
needless_raw_strings = "warn"
pointer_format = "warn"
rc_buffer = "warn"
rc_mutex = "warn"
# Conflicts with rustc unreachable_pub for crate-internal items in private modules
redundant_pub_crate = "allow"
redundant_type_annotations = "warn"
ref_option = "warn"
renamed_function_params = "warn"
rest_pat_in_fully_bound_structs = "warn"
same_name_method = "warn"
semicolon_outside_block = "warn"
str_to_string = "warn"
string_add = "warn"
tests_outside_test_module = "warn"
todo = "warn"
try_err = "warn"
undocumented_unsafe_blocks = "deny"
uninhabited_references = "warn"
unnecessary_safety_comment = "warn"
unnecessary_safety_doc = "warn"
unneeded_field_pattern = "warn"
unseparated_literal_suffix = "warn"
unwrap_used = "warn"
verbose_file_reads = "warn"
wildcard_imports = "warn"
wrong_self_convention = "warn"
```

Workspace members inherit these tables via `[lints] workspace = true`. Note that `cargo` reports `multiple_crate_versions` for transitive duplicates; allow it with a comment naming the dependency only when upstream leaves no fix.

## `rustfmt.toml`

Nightly template (drop `unstable_features` and unstable options when constrained to stable `rustfmt`):

```toml
unstable_features = true
# Set to the latest style edition supported by the active toolchain
style_edition = "2027"
condense_wildcard_suffixes = true
format_code_in_doc_comments = true
format_macro_matchers = true
group_imports = "StdExternalCrate"
hex_literal_case = "Lower"
imports_granularity = "Module"
max_width = 100
reorder_impl_items = true
use_field_init_shorthand = true
use_try_shorthand = true
```

## `clippy.toml`

```toml
allow-unwrap-in-tests = true
allow-expect-in-tests = true
allow-print-in-tests = true
# Set false for internal workspace crates with no external API stability promise
avoid-breaking-exported-api = false
doc-valid-idents = [".."]
```

Extend `doc-valid-idents` with domain acronyms and proper nouns that `clippy::doc_markdown` flags without backticks, keeping `".."` so Clippy inherits its defaults.

## `.cargo/config.toml`

Use the nightly template for own projects:

```toml
[unstable]
checksum-freshness = true
fine-grain-locking = true
gc = true
profile-hint-mostly-unused = true
profile-rustflags = true
rustc-unicode = true
rustdoc-depinfo = true
rustdoc-mergeable-info = true

[build]
rustflags = ["-Z", "unstable-options", "--jobs-frontend=0"]

[profile.dev]
rustflags = ["-Z", "share-generics=y"]

# Mark heavy cold dependencies to cut dev rebuild cost
# [profile.dev.package.<heavy-dep>]
# hint-mostly-unused = true

[profile.release]
rustflags = ["-Z", "mir-opt-level=3", "-Z", "inline-mir=yes"]

[profile.bench]
rustflags = ["-Z", "mir-opt-level=3", "-Z", "inline-mir=yes"]
```

For upstream PRs or constrained host builders (such as WASM extension hosts), omit unstable flags and keep only portable settings (or omit `.cargo/config.toml` if the repository does not use one):

```toml
[build]
rustflags = ["-C", "symbol-mangling-version=v0"]

[term]
color = "auto"
```

## `package.nix` (`crate2nix`)

Use only when the repository already has a Nix flake or Nix packaging is explicitly requested. Inject `RUSTC_BOOTSTRAP = 1` for workspace crates that rely on nightly features, and collapse `buildRustCrate`'s split `lib` and binary outputs into `out` to avoid a reference cycle:

```nix
{
  lib,
  pkgs,
}: let
  workspaceCrates = builtins.attrNames (import ./Cargo.nix {inherit pkgs;}).workspaceMembers;
  cargoNix = import ./Cargo.nix {
    inherit pkgs;
    defaultCrateOverrides =
      pkgs.defaultCrateOverrides
      // lib.genAttrs workspaceCrates (_: {
        RUSTC_BOOTSTRAP = 1;
      });
  };
in
  cargoNix.workspaceMembers.<bin-crate>.build.overrideAttrs (old: {
    name = "<bin-name>-${(lib.importTOML ./Cargo.toml).workspace.package.version}";

    # buildRustCrate's split "lib" output and the binary reference each other, a cycle Nix rejects
    outputs = ["out"];
    outputDev = ["out"];
    installPhase = ''
      runHook preInstall
      mkdir -p $out/bin
      cp -rP target/bin/* $out/bin/
      runHook postInstall
    '';

    meta =
      old.meta
      // {
        mainProgram = "<bin-name>";
      };
  })
```
