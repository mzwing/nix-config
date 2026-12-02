# nix config

My nix config for macOS and NixOS.

The NixOS Desktop part is under construction.

Reference welcome, but my config is not intended to be used as a template for your own config. It is highly opinionated and tailored to my personal preferences and workflow.

## Structure

- `ci/` - nix shims evaluated by CI
- `configs/` - per-software settings and co-located `_data/` assets
- `data/` - plain data shared across multiple components
- `environments/` - [devenv](https://devenv.sh) examples for different languages and tools
- `hosts/` - explicit host manifests; retired hosts stay in `hosts/_archived/` for reference
- `internal/` - host resolver, core baselines, and personal services
- `modules/` - reusable nix-darwin, NixOS, and Home Manager modules, packages, overlays, and helpers
- `patches/` - temporary upstream patches and watcher manifest
- `platforms/` - OS, hardware, and user baselines
- `scripts/` - rebuild, bootstrap, and CI scripts
- `secrets/` - secrets, managed by [agenix](https://github.com/ryantm/agenix)

## Usage

```shell
devenv shell # to quick start a shell with all required tools, default shell is bash
# If you want customized shell, use this:
devenv shell --shell {bash, zsh, fish, nu}

just # list all available shortcut commands
just darwin # to build and apply nix-darwin config
just lint # to run every check CI runs
```

## Agent skills

Skills are declarative, via [agent-skills-nix](https://github.com/Kyure-A/agent-skills-nix).

- `configs/ai/skills/_data/sources/*.nix` — one manifest per upstream repo. The filename is the source name.
- `configs/ai/skills/_data/sources.lock.json` — the resolved revisions. Evaluation fails if it disagrees with the manifests.

Use `just skills-update` to update the skills lock file.

## CI cache

This repo will use GitHub Actions to build and cache the packages which not yet cached in the substituters.

Most design is originally from [Misaka13514/flake](https://github.com/Misaka13514/flake).

The binary cache is [firn](https://github.com/so1ve/firn) at <https://nix-cache.service.mzwing.eu.org>, public key `nix-cache.service.mzwing.eu.org-1:ZI+74ziFu8O5j5jSAz45VTPo09uLYH7O8F2dBYBQYsk=`.

## Credits

- [Misaka13514/flake](https://github.com/Misaka13514/flake)
- [AsterisMono/nixcn-conf-2605-flakesharing](https://github.com/AsterisMono/nixcn-conf-2605-flakesharing)
- [ryan4yin/nix-darwin-kickstarter](https://github.com/ryan4yin/nix-darwin-kickstarter)

Super thx [Misaka13514](https://github.com/Misaka13514) for patient guidance and great help with my config!!!!!

## License

MIT License.
