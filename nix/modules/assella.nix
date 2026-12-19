# ASSella install and seeded (not managed) ACCELA.conf.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.moon-crab;
  target = import ../lib/target.nix { inherit config lib; };

  pkg = pkgs.moon-crab.assella;

  seed = pkgs.writeText "ACCELA.conf" ''
    [General]
    auto_skip_single_choice=true
    library_mode=true
    max_downloads=16
    sls_config_management=true
    slssteam_mode=true
    use_steamless=true
  '';

  userScoped = target.user != null;
in
{
  config = lib.mkIf (cfg.assella && userScoped) {
    environment.systemPackages = [ pkg ];

    system.activationScripts."moon-crab-assella" =
      import ../lib/activate.nix
        {
          inherit lib pkgs;
          user = target.user;
          home = target.home;
        }
        "assella"
        ''
          conf="$HOME/.config/Tachibana Labs/ACCELA.conf"
          if [ ! -e "$conf" ]; then
            mkdir -p "$(dirname "$conf")"
            install -m 644 ${seed} "$conf"
            own "$(dirname "$conf")"
            echo "moon-crab: seeded ACCELA.conf"
          fi
        '';
  };
}
