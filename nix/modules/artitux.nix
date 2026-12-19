# Artitux launcher/runtime and optional kernel module wiring.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.moon-crab;
  pkg = pkgs.moon-crab.artitux;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.artitux.enable {
      environment.systemPackages = [ pkg ];

      programs.moon-crab.steam.extraPkgs = [ pkg ];
    })

    (lib.mkIf cfg.artitux.kmod.enable {
      boot.extraModulePackages = [
        (config.boot.kernelPackages.callPackage ../packages/artitux-kmod.nix { })
      ];

      boot.kernelModules = lib.mkIf cfg.artitux.kmod.autoload [ "artitux_kmod" ];
    })
  ];
}
