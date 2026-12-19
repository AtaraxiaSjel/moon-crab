# SLSsteam injection: one override of the Steam package carrying LD_AUDIT
# from the active flavor; the moon flavor also refreshes signed pattern
# metadata on the host before Steam enters bwrap.
#
# The two flavors ship the same single-artefact shape (upstream: one
# SLSsteam.so, moon: one 64-bit SLSsteam.so for the steamrt64 client) and
# both builders expose the same `ldAudit` attribute — so this module has no
# flavor branches, only one path selection. slssteam-config.nix owns the
# declarative config.yaml half.
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.moon-crab;
  steamCfg = cfg.steam;
  target = import ../lib/target.nix { inherit config lib; };

  sls =
    if cfg.slssteam.flavor == "moon" then pkgs.moon-crab.slsteam-moon else pkgs.moon-crab.slssteam;

  injectionOn = cfg.slssteam.enable || cfg.luatools.enable;
  cloudredirectOn = cfg.cloudredirect.enable;
  cloudredirectActive = cloudredirectOn && target.home != null;

  moonPatternRefresh = cfg.slssteam.flavor == "moon" && injectionOn;

  patternRefreshHook = lib.optionalString moonPatternRefresh (
    let
      helper = pkgs.writeShellScript "moon-crab-pattern-refresh" ''
        unset LD_AUDIT LD_PRELOAD LD_LIBRARY_PATH

        steam_root=
        for _slsm_root in "$HOME/.steam/steam" \
                          "$HOME/.steam/debian-installation" \
                          "$HOME/.local/share/Steam"; do
          if [ -f "$_slsm_root/steamrt64/steamclient.so" ] && \
             [ -f "$_slsm_root/steamrt64/steamui.so" ]; then
            steam_root="$_slsm_root"
            break
          fi
        done
        [ -n "$steam_root" ] || exit 0

        config_root="''${XDG_CONFIG_HOME:-$HOME/.config}"
        case "$config_root" in
          /*) ;;
          *) config_root="$HOME/.config" ;;
        esac

        _slsm_helper="${sls.patternRefresh}"
        if "$_slsm_helper" --cache-only \
             --steam-root "$steam_root" --config-root "$config_root" \
             >/dev/null 2>&1 </dev/null; then
          (
            trap ''' HUP
            "$_slsm_helper" \
              --steam-root "$steam_root" --config-root "$config_root"
          ) >/dev/null 2>&1 </dev/null &
        else
          "$_slsm_helper" \
            --steam-root "$steam_root" --config-root "$config_root" \
            >/dev/null 2>&1 </dev/null || true
        fi
      '';
    in
    "\n"
    + ''
      if [ "''${0##*/}" != "steam-run" ]; then
        "${helper}" || true
      fi
    ''
  );

  # The marker rides through pre-bwrap env; steam-run fails the $0 guard and
  # therefore never loads the hook. extraProfile runs after /etc/profile has
  # applied extraEnv, so extest/user LD_PRELOAD values stay intact.
  cloudredirectMarker = lib.optionalString cloudredirectActive (
    "\n"
    + ''
      if [ "''${0##*/}" != "steam-run" ]; then
        export MOON_CRAB_CLOUDREDIRECT=1
      fi
    ''
  );

  cloudredirectProfile = lib.optionalString cloudredirectActive (
    let
      hook = lib.escapeShellArg "${target.home}/.local/share/CloudRedirect/cloud_redirect.so";
    in
    ''
      if [ -n "''${MOON_CRAB_CLOUDREDIRECT:-}" ]; then
        unset MOON_CRAB_CLOUDREDIRECT
        cr_so=${hook}
        if [ -f "$cr_so" ] \
          && [ "$(od -An -tu1 -j4 -N1 "$cr_so" | tr -d ' ')" = "2" ]; then
          case ":$LD_PRELOAD:" in
            *":$cr_so:"*) ;;
            *) export LD_PRELOAD="$cr_so''${LD_PRELOAD:+:$LD_PRELOAD}" ;;
          esac
        fi
      fi
    ''
  );

  steamBase = if steamCfg.package != null then steamCfg.package else pkgs.steam;

  steamNeeded = injectionOn || cloudredirectOn;
  steamOn = if steamCfg.enable == null then steamNeeded else steamCfg.enable;

  passthrough = removeAttrs steamCfg [
    "enable"
    "package"
    "extraPkgs"
    "extraEnv"
    "extraBwrapArgs"
  ];

  needsOverride =
    steamOn
    && (injectionOn || cloudredirectOn || steamCfg.package != null || steamCfg.extraPkgs != [ ]);

  needsWrap =
    injectionOn
    || cloudredirectOn
    || steamCfg.extraPkgs != [ ]
    || steamCfg.extraEnv != { }
    || steamCfg.extraBwrapArgs != [ ];
in
{
  config = lib.mkMerge [
    (lib.mkIf steamOn {
      programs.steam.enable = lib.mkDefault true;
    })
    (lib.mkIf (passthrough != { }) { programs.steam = passthrough; })
    (lib.mkIf needsOverride {
      programs.steam.package =
        if steamCfg.package != null && !needsWrap then
          steamCfg.package
        else
          steamBase.override (prev: {
            extraPkgs = p: steamCfg.extraPkgs;
            extraEnv =
              lib.optionalAttrs injectionOn {
                LD_AUDIT = sls.ldAudit;
              }
              // steamCfg.extraEnv;
            # bubblewrap starts with a fresh mount namespace where /sys does
            # not exist, so Mesa cannot resolve /sys/class/drm, refuses to
            # load i915/iris, and falls back to llvmpipe; Steam's 32-bit vgui2
            # then gets no GLX visual and fatal-asserts. One read-only bind.
            extraBwrapArgs = [ "--ro-bind /sys /sys" ] ++ steamCfg.extraBwrapArgs;
            extraPreBwrapCmds = (prev.extraPreBwrapCmds or "") + patternRefreshHook + cloudredirectMarker;
            extraProfile = (prev.extraProfile or "") + cloudredirectProfile;
          });
    })
  ];
}
