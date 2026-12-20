# moon-crab

Minimal NixOS flake for the moon stack: SLSsteam injection (upstream or the
slsteam-moon fork), Lumen + LuaTools, CloudRedirect hook + CLI, ASSella, and
Artitux.

## Use

```nix
{
  inputs.moon-crab.url = "github:ataraxiasjel/moon-crab";
  # ...
  imports = [ moon-crab.nixosModules.default ];

  programs.moon-crab = {
    slssteam.enable = true;
    slssteam.flavor = "moon"; # "moon" (default) | "upstream" (steamrt64 client)
    luatools.enable = true;      # needs flavor "moon"; configure Cloud Saves in Lumen
    cloudredirect.enable = true; # needs flavor "moon" + SLSsteam injection; cloud stays enabled
    assella = true;              # optional depot downloader
    artitux.enable = true;       # optional Artifact runtime: launcher + Artitux.so
    artitux.kmod.enable = true;  # optional companion kernel module
    artitux.kmod.autoload = true; # default; false keeps it available but loads manually
    slssteam.settings = {        # optional declarative config.yaml
      PlayNotOwnedGames = true;
      # DisableCloud = true conflicts with cloudredirect.enable
    };
  };
}
```

No home-manager involved: user-scoped files are written by system activation
snippets on every `nixos-rebuild switch`. The target must be a normal user
(`isNormalUser = true`) with a real home directory (not `/var/empty`). With
exactly one normal user that user is auto-detected; with zero or several
normal users set `programs.moon-crab.user` explicitly (an explicit value
overrides auto-detection).

The NixOS module injects its own overlay: every moon-crab package is built
from this flake's pinned nixpkgs (follow-aware, if you override
`moon-crab.inputs.nixpkgs`), not from your system's nixpkgs, and shows up as
`pkgs.moon-crab.*` in the system pkgs. The only exception is the SLSsteam
LD_AUDIT libs, which are rebuilt from your system's nixpkgs because they
must match the glibc of the Steam FHS process they audit. `artitux-kmod` is
not in the overlay at all: an overlay cannot see `boot.kernelPackages`, so
the NixOS module builds it directly from `config.boot.kernelPackages`.
Standalone `packages.artitux-kmod` pins the flake's `linuxPackages_latest`
and is not a drop-in for `boot.extraModulePackages` on another kernel. If
you don't import the module, instantiate `nix/packages/artitux-kmod.nix`
through your own `kernelPackages` and use `packages`/`overlays.default`
directly.

## Layout

- `nix/versions.json` — every upstream pin (tag + SRI hash). One edit (or one
  `ci/update-versions.sh` run) bumps everything.
- `nix/packages/` — one builder per artefact; both SLSsteam flavors expose the
  same `ldAudit`/`defaultConfig` attributes, so consumers never branch.
  `cloudredirect-moon` is the prebuilt-binary exception (see Notes).
- `nix/modules/` — `options.nix` (all options + assertions), `slssteam.nix`
  (injection), `slssteam-config.nix` (config.yaml), `cloudredirect.nix`,
  `luatools.nix`, `assella.nix`, `artitux.nix`.
- `ci/update-versions.sh` — refreshes versions.json from latest GitHub
  releases (tag + hash together, never by hand).
- `ci/publish-niks3.sh` — pushes selected package closures to the personal
  niks3 cache and verifies them.
- `.github/workflows/` — `check.yml` (flake check, builds, fmt),
  `cache-niks3.yml` (push all package closures except `assella` to niks3 on
  dev pushes / weekly; requires `NIKS3_API_TOKEN` secret),
  `update-versions.yml` (daily version-bump PR), `update-flake.yml` (weekly
  `flake.lock` bump PR), `merge-update.yml` (auto-merge update PRs on green
  check).

## Notes

- `slssteam.flavor` defaults to `moon` (slsteam-moon build with
  `pattern-refresh` and the moon-only `DisableCloud` default when CloudRedirect
  is off); set `flavor = "upstream"` to opt into upstream AceSLS/SLSsteam.
- All three moon-stack builds compile from source (rev + NAR hash): upstream
  as a 64-bit object, slsteam-moon since v3.0 as the 64-bit object for the
  steamrt64 client (the Makefile dropped `-m32` and `library-inject.so`; the
  ogb4n/slsteam-moon-x64 interim port is retired), and Lumen from its pinned
  source tree. Upstream SLSsteam vendors protobuf/yaml-cpp/libmem/LuaBridge,
  takes only curl/dbus/luajit from nixpkgs, and bakes `GIT_COMMIT_HASH` from
  the pinned rev. SLSsteam.so's NEEDED stays minimal (pthread/dl + standard
  libs) and it is linked with `-Wl,--build-id`; curl resolves via dlopen at
  runtime. slsteam-moon also builds `bin/pattern-refresh`, linked against Nix
  curl/openssl with a RUNPATH; the Steam FHS wrapper's `extraPreBwrapCmds`
  runs it on the host before Steam enters bwrap, using upstream's cache-only
  fast path plus a detached background refresh.
- With LuaTools enabled, activation also writes the upstream restart launcher
  path `~/.local/share/SLSsteam/path/steam`, a small wrapper that execs the
  wrapped NixOS Steam package. Lumen's "Save and restart" preflights
  `restart_steam.sh --check`, which requires that executable, and the LuaTools
  backend restart helper prefers the same path.
- LuaTools/Lumen execution: dists are assembled in the store and copied by
  activation into real `~/.local/share/Lumen` dirs because the runtime writes
  config, manifest packs, and logs there. The Lumen binary runs natively via a
  shim, never inside `steam-run`: peerauth reads `/proc/PID/{exe,fd}`
  readlinks (which bwrap breaks) and the audit environment is dropped.
- `lumen`, `luatools`, and `slsteam-moon` are built from the source pins in
  `nix/versions.json` (currently `v3.2`), not release zips;
  `ci/update-versions.sh` advances source pins to the latest release tag and
  never rolls a HEAD pin back to the tag's rev.
- `slssteam.settings` merge: merged with yq-go over the active flavor's
  default config into a real `~/.config/SLSsteam/config.yaml`, not a store
  symlink (SLSsteam's watcher and LuaTools rewrite it at runtime). Live
  `ManifestPins`/`FakeAppIds` are carried over on every activation unless
  declared explicitly.
- `programs.moon-crab.steam` is a small typed subset (enable/package/extraPkgs/
  extraEnv/extraBwrapArgs + freeform passthrough), shaped so a future
  steam-config-nix import can extend it without reshaping consumers.
- CloudRedirect is currently pinned to upstream prebuilt tag `v2.6.7`:
  upstream's checked-in x86-64 binaries `cloud_redirect.so` and
  `cloud_redirect_cli` (fetched by revision from upstream's repo) are
  packaged byte-for-byte (no patchelf/strip). Upstream builds them in an
  Ubuntu 22.04 (glibc 2.35) container with static minimal curl/OpenSSL for
  Steam runtime compatibility; building from source is a future change.
  Activation copies them to `~/.local/share/CloudRedirect/` (the paths Lumen
  hardcodes) and seeds `~/.config/CloudRedirect/config.json` with provider
  `local` only when it is missing, leaving existing config, tokens, storage,
  logs, `disable`, and stamps untouched. The hook is loaded through the Steam
  FHS profile after `LD_AUDIT` has been applied, only on real Steam launches
  (`steam-run` is excluded), and prepends to any existing `LD_PRELOAD` without
  duplicates.
  Provider setup is left to Lumen Settings -> Cloud Saves when LuaTools/Lumen
  is enabled, or to `~/.config/CloudRedirect/config.json` otherwise.
  CloudRedirect requires SLSsteam flavor `moon` + injection; on the moon stack
  with CloudRedirect off, `slssteam.settings.DisableCloud` defaults to `true`
  (explicit `false` wins). Enabling CloudRedirect defaults/writes
  `DisableCloud: false`, rewriting a stale `yes` left by an earlier
  CloudRedirect-off run, while truthy explicit `DisableCloud` is rejected by
  evaluation. Automated checks cover eval/activation wiring only; real Steam
  launch and cloud-save behavior still need manual testing.
- The Artitux package builds Artitux.so through upstream's own `cargo xtask`
  and generates the launcher by running upstream's install.sh in the builder
  against a local curl shim (no network; the lib path is rewritten to the
  store). Its vendored deps come from the checked-in
  `nix/packages/artitux-cargo.lock` (refreshed by `ci/update-versions.sh`
  from the hash-verified source), so there is no extra hash to bump.
  `artitux-kmod` must be instantiated through a kernelPackages set
  (`kernelPackages.callPackage` injects the kernel): the NixOS module builds
  it against `config.boot.kernelPackages`, the overlay intentionally omits
  it, and the standalone package pins the flake's `linuxPackages_latest`.
  Do not use the standalone package with `boot.extraModulePackages` for a
  different kernel.
- `programs.moon-crab.artitux.enable` installs the launcher and Artitux.so
  system-wide and adds them to the Steam FHS environment only when Steam is
  enabled explicitly (`programs.moon-crab.steam.enable = true`) or by a
  feature that turns Steam on (`slssteam`, `luatools`, `cloudredirect`);
  Artitux alone does not enable Steam.
- ASSella: release AppImage wrapped with `wrapType2`; strips `QT_PLUGIN_PATH`
  so nixpkgs Qt plugins do not mix with bundled PyQt6 (private-ABI mismatch
  in KDE). `ACCELA.conf` is seeded only when missing with the
  installer-forced keys, never managed (QSettings rewrites it).
- `artitux_kmod`: per-process UMIP (SGDT/SIDT) fixup and lazy userspace
  `XCR0=0x7` for VBS 2.0 releases, exposed via `/dev/artitux`; upstream only
  has a DKMS Makefile target so kbuild `modules_install` is used;
  `MODULE_VERSION` lives in `kmod/main.c`; the userspace `make cli` helper is
  not packaged.
- Activation helper contract: activation snippets run as root with `HOME`,
  `USER`, and `LOGNAME` set to the target user; `run`/`own` helpers are in
  scope (`own` chowns to the target); failures are recorded via `_status`
  without aborting the switch.
- `luatools.service` installs a systemd user unit restricted to the target
  user via `ConditionUser`. Plain moon `slssteam.enable` needs a target user
  (because the moon default `DisableCloud` writes `config.yaml`); upstream
  plain injection does not.
