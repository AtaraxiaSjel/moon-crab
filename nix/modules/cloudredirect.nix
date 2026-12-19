# CloudRedirect: deploys the LD_PRELOAD hook + CLI into
# ~/.local/share/CloudRedirect (Lumen hardcodes those paths) and seeds a local
# provider config only when none exists. The Steam wrapper loads the hook via
# the profile script in slssteam.nix; config/tokens/storage/logs stay owned by
# Lumen/CloudRedirect at runtime.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.moon-crab;
  target = import ../lib/target.nix { inherit config lib; };

  pkg = pkgs.moon-crab.cloudredirect-moon;

  userScoped = target.user != null;
  home = if target.home != null then target.home else "";
in
{
  config = lib.mkMerge [
    # Moon-only default: the moon config template ships DisableCloud: no
    # (cloud RPCs enabled) so CloudRedirect can work; set it to true when
    # CloudRedirect is off. Gating on the moon stack (not !cloudredirect.enable
    # alone) keeps bare systems free of default settings, which would otherwise
    # trigger the config activation and needsUser everywhere.
    (lib.mkIf
      (
        cfg.slssteam.flavor == "moon"
        && (cfg.slssteam.enable || cfg.luatools.enable)
        && !cfg.cloudredirect.enable
      )
      {
        programs.moon-crab.slssteam.settings.DisableCloud = lib.mkDefault true;
      }
    )

    # With CloudRedirect enabled, write DisableCloud: no so a stale yes from
    # an earlier CloudRedirect-off activation is rewritten; explicit user
    # values still win (true is rejected by the options assertion).
    (lib.mkIf (cfg.cloudredirect.enable && (cfg.slssteam.enable || cfg.luatools.enable)) {
      programs.moon-crab.slssteam.settings.DisableCloud = lib.mkDefault false;
    })

    (lib.mkIf (cfg.cloudredirect.enable && userScoped) {
      system.activationScripts."moon-crab-cloudredirect" =
        import ../lib/activate.nix
          {
            inherit lib pkgs;
            user = target.user;
            inherit home;
          }
          "cloudredirect"
          ''
            data_dir="$HOME/.local/share/CloudRedirect"
            config_dir="$HOME/.config/CloudRedirect"
            config_file="$config_dir/config.json"

            config_dir_created=0
            if [ ! -d "$config_dir" ]; then
              mkdir -p "$config_dir"
              config_dir_created=1
            fi
            mkdir -p "$data_dir"

            installFile() {
              src=$1 dst=$2 label=$3
              if [ -f "$dst" ] && [ ! -L "$dst" ] && cmp -s "$src" "$dst"; then
                echo "moon-crab: CloudRedirect $label is up to date"
                return 0
              fi
              install -m 0755 "$src" "$dst.tmp.moon-crab"
              mv -f "$dst.tmp.moon-crab" "$dst"
              own "$dst"
              echo "moon-crab: installed CloudRedirect $label to $dst"
            }
            installFile "${pkg.hook}" "$data_dir/cloud_redirect.so" "hook"
            installFile "${pkg.cli}" "$data_dir/cloud_redirect_cli" "CLI"

            if [ ! -e "$config_file" ] && [ ! -L "$config_file" ]; then
              seed_tmp="$config_file.tmp.moon-crab"
              (
                umask 077
                printf '%s\n' '{"provider":"local"}' > "$seed_tmp"
              )
              chmod 0600 "$seed_tmp"
              mv -f "$seed_tmp" "$config_file"
              own "$config_file"
              echo "moon-crab: seeded CloudRedirect config.json"
            fi

            own "$data_dir"
            if [ "$config_dir_created" = 1 ]; then
              own "$config_dir"
            fi
          '';
    })
  ];
}
