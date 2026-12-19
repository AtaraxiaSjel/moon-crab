# Central option surface and cross-feature assertions.
{ config, lib, ... }:
let
  target = import ../lib/target.nix { inherit config lib; };
  cfg = config.programs.moon-crab;

  # Moon injection without CloudRedirect applies a default DisableCloud=true,
  # which writes ~/.config/SLSsteam/config.yaml and therefore needs a user.
  needsUser =
    cfg.slssteam.settings != { }
    || (cfg.slssteam.enable && cfg.slssteam.flavor == "moon" && !cfg.cloudredirect.enable)
    || cfg.luatools.enable
    || cfg.assella
    || cfg.cloudredirect.enable;

  targetExists = target.user != null && config.users.users ? ${target.user};
  targetIsNormal = targetExists && (config.users.users.${target.user}.isNormalUser or false);
  targetHomeValid = targetExists && target.home != null && target.home != "/var/empty";

  disableCloud = cfg.slssteam.settings.DisableCloud or null;
  disableCloudTruthy =
    disableCloud == true
    || (
      lib.isString disableCloud
      && lib.elem (lib.toLower disableCloud) [
        "true"
        "yes"
        "on"
        "y"
        "1"
      ]
    );
in
{
  options.programs.moon-crab = {
    user = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "alice";
      description = ''
        The user the user-scoped features (SLSsteam config, LuaTools,
        CloudRedirect, ASSella) are configured for. Leave unset when the
        system has exactly one normal user — that one is used; an explicit
        value overrides auto-detection. With zero or several normal users, set
        it explicitly. The target user must exist, have isNormalUser = true,
        and have a real home directory (not /var/empty).
      '';
    };

    steam = lib.mkOption {
      type = lib.types.submodule {
        freeformType = lib.types.attrsOf lib.types.anything;
        options = {
          enable = lib.mkOption {
            type = lib.types.nullOr lib.types.bool;
            default = null;
            description = ''
              Whether the Steam client is enabled. Leave unset (null) and the
              features turn it on themselves when they need it; set true to
              install Steam without them, false to force it off: slssteam,
              luatools, and cloudredirect fail evaluation when steam.enable =
              false instead of silently doing nothing.
            '';
          };
          package = lib.mkOption {
            type = lib.types.nullOr lib.types.package;
            default = null;
            description = ''
              The Steam package everything is built on. Null means pkgs.steam;
              injection and extraPkgs are applied on top of whatever is set.
            '';
          };
          extraPkgs = lib.mkOption {
            type = lib.types.listOf lib.types.package;
            default = [ ];
            description = "Extra libraries for the Steam FHS environment.";
          };
          extraEnv = lib.mkOption {
            type = lib.types.attrsOf lib.types.str;
            default = { };
            description = "Extra environment for the Steam wrapper.";
          };
          extraBwrapArgs = lib.mkOption {
            type = lib.types.listOf lib.types.str;
            default = [ ];
            description = "Extra bubblewrap arguments for the Steam wrapper.";
          };
        };
      };
      default = { };
      description = ''
        The Steam client. enable = null (default) lets features turn Steam on
        when they need it; package/extraPkgs/extraEnv/extraBwrapArgs are
        applied on top of the package. Anything else is forwarded verbatim to
        programs.steam (freeform passthrough).
      '';
    };

    slssteam = {
      enable = lib.mkEnableOption "SLSsteam injection into Steam";
      flavor = lib.mkOption {
        type = lib.types.enum [
          "upstream"
          "moon"
        ];
        default = "moon";
        description = ''
          Which SLSsteam build to inject: "moon" (default) is the slsteam-moon
          fork with a native Lua manifest importer, required by luatools;
          "upstream" is an explicit opt-out to upstream AceSLS/SLSsteam.
        '';
      };
      settings = lib.mkOption {
        type = lib.types.attrsOf lib.types.anything;
        default = { };
        example = {
          PlayNotOwnedGames = true;
          DisableCloud = true;
        };
        description = ''
          Declarative SLSsteam configuration. Anything written here is merged
          over the active flavor's own default config and written to
          ~/.config/SLSsteam/config.yaml as a real file (not a store
          symlink), so SLSsteam and the LuaTools plugin can keep writing to
          it. Leave empty to leave the file alone entirely.
        '';
      };
    };

    luatools = {
      enable = lib.mkEnableOption ''
        the LuaTools stack for the moon flavor: Lumen (backend) plus the
        LuaTools plugin under ~/.local/share/Lumen, with a `lumen` launcher
        command. Requires slssteam flavor "moon".
      '';
      service = lib.mkEnableOption ''
        running Lumen as a systemd user service (starts at login,
        Restart=on-failure) instead of the steam-wrapper sidecar. Requires
        luatools.enable = true; the unit is restricted to the target user via
        ConditionUser.
      '';
    };

    assella = lib.mkEnableOption "ASSella (Steam depot downloader)";

    cloudredirect = {
      enable = lib.mkEnableOption ''
        CloudRedirect: deploys the LD_PRELOAD hook and CLI for the target user
        and loads the hook into Steam. Requires
        programs.moon-crab.slssteam.flavor = "moon" and SLSsteam injection
        (slssteam.enable or luatools.enable). Configure the provider in Lumen
        Settings -> Cloud Saves when LuaTools/Lumen is enabled, otherwise in
        ~/.config/CloudRedirect/config.json. Cloud saves must stay enabled:
        do not set slssteam.settings.DisableCloud to a truthy value
        (DisableCloud must be no/false).
      '';
    };

    artitux = {
      enable = lib.mkEnableOption ''
        Artitux (LD_PRELOAD runtime for Artifact releases): installs the
        launcher plus Artitux.so system-wide and adds them to the Steam
        environment only when Steam is enabled explicitly
        (programs.moon-crab.steam.enable = true) or by a feature that turns
        Steam on (slssteam, luatools, cloudredirect); enabling Artitux alone
        does not enable Steam.
      '';
      kmod = {
        enable = lib.mkEnableOption ''
          The artitux_kmod kernel module: per-process UMIP (SGDT/SIDT) fixup
          and lazy userspace XCR0=0x7 for VBS 2.0 releases, exposed as
          /dev/artitux.
        '';
        autoload = lib.mkOption {
          type = lib.types.bool;
          default = true;
          description = ''
            Add artitux_kmod to boot.kernelModules so it loads at boot.
          '';
        };
      };
    };
  };

  config.assertions = [
    {
      assertion = !cfg.luatools.enable || cfg.slssteam.flavor == "moon";
      message = ''
        programs.moon-crab.luatools.enable requires
        programs.moon-crab.slssteam.flavor = "moon": the Lumen backend
        drives slsteam-moon's Lua manifest importer, which upstream
        SLSsteam lacks.
      '';
    }
    {
      assertion = !cfg.cloudredirect.enable || cfg.slssteam.flavor == "moon";
      message = ''
        programs.moon-crab.cloudredirect.enable requires
        programs.moon-crab.slssteam.flavor = "moon": CloudRedirect is only
        supported with the slsteam-moon build.
      '';
    }
    {
      assertion = !cfg.cloudredirect.enable || cfg.slssteam.enable || cfg.luatools.enable;
      message = ''
        programs.moon-crab.cloudredirect.enable requires SLSsteam injection:
        enable programs.moon-crab.slssteam.enable or
        programs.moon-crab.luatools.enable.
      '';
    }
    {
      assertion = !cfg.cloudredirect.enable || !disableCloudTruthy;
      message = ''
        programs.moon-crab.cloudredirect.enable requires cloud saves/RPCs to
        stay enabled: remove programs.moon-crab.slssteam.settings.DisableCloud
        or set it to false (DisableCloud: no in config.yaml). CloudRedirect
        cannot work while cloud is disabled.
      '';
    }
    {
      assertion =
        cfg.steam.enable != false
        || !(cfg.slssteam.enable || cfg.luatools.enable || cfg.cloudredirect.enable);
      message = ''
        programs.moon-crab.steam.enable = false conflicts with an enabled
        feature requiring Steam (programs.moon-crab.slssteam.enable,
        programs.moon-crab.luatools.enable, or
        programs.moon-crab.cloudredirect.enable). Enable Steam or disable the
        feature.
      '';
    }
    {
      assertion = cfg.user == null || config.users.users ? ${cfg.user};
      message = ''
        programs.moon-crab.user is set to "${toString cfg.user}", but
        users.users.${toString cfg.user} does not exist. Declare the user
        first (users.users.<name>.isNormalUser = true).
      '';
    }
    {
      assertion = !needsUser || target.user != null;
      message = ''
        moon-crab: a user-scoped option is set, but no target user resolves
        (zero or several normal users on this system). Set
        programs.moon-crab.user = "<name>";.
      '';
    }
    {
      assertion = target.user == null || !targetExists || targetIsNormal;
      message = ''
        programs.moon-crab target user "${
          if target.user == null then "<unset>" else toString target.user
        }" exists but is not a normal user. Set
        users.users.${if target.user == null then "<name>" else toString target.user}.isNormalUser = true.
      '';
    }
    {
      assertion = target.user == null || !targetExists || !targetIsNormal || targetHomeValid;
      message = ''
        programs.moon-crab target user "${
          if target.user == null then "<unset>" else toString target.user
        }" has no usable home directory (home is unset or "/var/empty"). Set
        users.users.${
          if target.user == null then "<name>" else toString target.user
        }.home to a real home directory.
      '';
    }
    {
      assertion = !cfg.luatools.service || cfg.luatools.enable;
      message = ''
        programs.moon-crab.luatools.service = true requires
        programs.moon-crab.luatools.enable = true.
      '';
    }
  ];
}
