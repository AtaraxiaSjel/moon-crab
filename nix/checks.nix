# Eval checks for checks.<system>.
{
  nixpkgs,
  pkgs,
  self,
  system,
}:
let
  lib = nixpkgs.lib;

  pkgsWithOverlay = import nixpkgs {
    inherit system;
    config.allowUnfree = true;
    overlays = [ self.overlays.default ];
  };

  evalSystemWith =
    base: extraModule:
    lib.nixosSystem {
      inherit system;
      modules = [
        self.nixosModules.default
        {
          nixpkgs.config.allowUnfree = true;
          boot.loader.grub.enable = false;
          fileSystems."/" = {
            device = "/dev/null";
            fsType = "tmpfs";
          };
        }
        base
        extraModule
      ];
    };

  evalSystem = evalSystemWith {
    users.users.alice.isNormalUser = true;
    programs.moon-crab.user = "alice";
  };

  # A passing eval test: compute the probe string at eval time, fail
  # the build if it comes out empty.
  expect =
    name: probe:
    pkgs.runCommand "check-${name}" { } ''
      probe=${lib.escapeShellArg probe}
      [ -n "$probe" ] || { echo "${name}: probe is empty" >&2; exit 1; }
      echo "${name}: $probe" > $out
    '';

  bare = evalSystem { };
  upstream = evalSystem {
    programs.moon-crab.slssteam.enable = true;
    programs.moon-crab.slssteam.flavor = "upstream";
  };
  fullMoon = evalSystem {
    programs.moon-crab.slssteam.enable = true;
    programs.moon-crab.slssteam.settings = {
      DisableCloud = true;
    };
    programs.moon-crab.luatools.enable = true;
    programs.moon-crab.assella = true;
  };
  fullArtitux = evalSystem {
    programs.moon-crab.artitux.enable = true;
    programs.moon-crab.artitux.kmod.enable = true;
  };
  artituxManualLoad = evalSystem {
    programs.moon-crab.artitux.enable = true;
    programs.moon-crab.artitux.kmod.enable = true;
    programs.moon-crab.artitux.kmod.autoload = false;
  };
  artituxWithSteam = evalSystem {
    programs.moon-crab.artitux.enable = true;
    programs.moon-crab.steam.enable = true;
  };
  cloudRedirect = evalSystem {
    programs.moon-crab.slssteam.enable = true;
    programs.moon-crab.cloudredirect.enable = true;
  };
  moonNoCloudRedirect = evalSystem {
    programs.moon-crab.slssteam.enable = true;
  };
  moonNoCloudRedirectExplicit = evalSystem {
    programs.moon-crab.slssteam.enable = true;
    programs.moon-crab.slssteam.settings.DisableCloud = false;
  };
  # luatools on the upstream flavor must fail evaluation.
  badCombo = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.slssteam.flavor = "upstream";
      programs.moon-crab.luatools.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  badCloudRedirectFlavor = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.slssteam.enable = true;
      programs.moon-crab.slssteam.flavor = "upstream";
      programs.moon-crab.cloudredirect.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  badCloudRedirectNoInjection = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.cloudredirect.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  badCloudRedirectDisableCloud = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.slssteam.enable = true;
      programs.moon-crab.cloudredirect.enable = true;
      programs.moon-crab.slssteam.settings.DisableCloud = true;
    }).config.system.build.toplevel.drvPath
  );
  badCloudRedirectDisableCloudString = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.slssteam.enable = true;
      programs.moon-crab.cloudredirect.enable = true;
      programs.moon-crab.slssteam.settings.DisableCloud = "yes";
    }).config.system.build.toplevel.drvPath
  );
  badSteamOffSlssteam = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.steam.enable = false;
      programs.moon-crab.slssteam.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  badSteamOffLuatools = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.steam.enable = false;
      programs.moon-crab.luatools.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  badSteamOffCloudRedirect = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.steam.enable = false;
      programs.moon-crab.slssteam.enable = true;
      programs.moon-crab.cloudredirect.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  steamOffAssella = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.steam.enable = false;
      programs.moon-crab.assella = true;
    }).config.system.build.toplevel.drvPath
  );
  steamOffNoFeaturesSystem = evalSystem {
    programs.moon-crab.steam.enable = false;
  };
  steamOffNoFeatures = builtins.tryEval steamOffNoFeaturesSystem.config.system.build.toplevel.drvPath;

  # Auto-detect the sole normal user (alice) without explicit user.
  autoDetectSingleSystem =
    evalSystemWith
      {
        users.users.alice.isNormalUser = true;
      }
      {
        programs.moon-crab.slssteam.enable = true;
      };
  autoDetectSingle = builtins.tryEval (autoDetectSingleSystem.config.system.build.toplevel.drvPath);

  # Zero normal users: moon needs a user (default DisableCloud write),
  # upstream plain injection and steam-only do not.
  noUsersMoon = builtins.tryEval (
    (evalSystemWith { } {
      programs.moon-crab.slssteam.enable = true;
    }).config.system.build.toplevel.drvPath
  );
  noUsersUpstream = builtins.tryEval (
    (evalSystemWith { } {
      programs.moon-crab.slssteam.enable = true;
      programs.moon-crab.slssteam.flavor = "upstream";
    }).config.system.build.toplevel.drvPath
  );
  noUsersSteamOnly = builtins.tryEval (
    (evalSystemWith { } {
      programs.moon-crab.steam.enable = true;
    }).config.system.build.toplevel.drvPath
  );

  # Two normal users: auto-detect is ambiguous, explicit user works.
  twoUsersNoExplicit = builtins.tryEval (
    (evalSystemWith
      {
        users.users.alice.isNormalUser = true;
        users.users.bob.isNormalUser = true;
      }
      {
        programs.moon-crab.luatools.enable = true;
      }
    ).config.system.build.toplevel.drvPath
  );
  twoUsersExplicitSystem =
    evalSystemWith
      {
        users.users.alice.isNormalUser = true;
        users.users.bob.isNormalUser = true;
      }
      {
        programs.moon-crab.user = "alice";
        programs.moon-crab.luatools.enable = true;
      };
  twoUsersExplicit = builtins.tryEval (twoUsersExplicitSystem.config.system.build.toplevel.drvPath);

  # Invalid explicit targets.
  invalidUserNotNormal = builtins.tryEval (
    (evalSystemWith
      {
        users.users.alice.isNormalUser = false;
      }
      {
        programs.moon-crab.user = "alice";
        programs.moon-crab.slssteam.enable = true;
      }
    ).config.system.build.toplevel.drvPath
  );
  invalidUserMissing = builtins.tryEval (
    (evalSystemWith
      {
        users.users.alice.isNormalUser = true;
      }
      {
        programs.moon-crab.user = "ghost";
        programs.moon-crab.assella = true;
      }
    ).config.system.build.toplevel.drvPath
  );
  invalidUserHome = builtins.tryEval (
    (evalSystemWith
      {
        users.users.alice.isNormalUser = true;
        users.users.alice.home = "/var/empty";
      }
      {
        programs.moon-crab.user = "alice";
        programs.moon-crab.assella = true;
      }
    ).config.system.build.toplevel.drvPath
  );

  # LuaTools service mode requires enable and is ConditionUser-scoped.
  luatoolsServiceSystem = evalSystem {
    programs.moon-crab.luatools.enable = true;
    programs.moon-crab.luatools.service = true;
  };
  luatoolsService = builtins.tryEval (luatoolsServiceSystem.config.system.build.toplevel.drvPath);
  luatoolsServiceWithoutEnable = builtins.tryEval (
    (evalSystem {
      programs.moon-crab.luatools.service = true;
    }).config.system.build.toplevel.drvPath
  );
in
{
  eval-bare-steam-off = expect "bare-steam-off" (
    if !(bare.config.programs.steam.enable or false) then "off" else ""
  );
  eval-default-flavor = expect "default-flavor" (
    if bare.config.programs.moon-crab.slssteam.flavor == "moon" then "moon" else ""
  );
  eval-upstream-flavor = expect "upstream-flavor" (
    if
      upstream.config.programs.moon-crab.slssteam.flavor == "upstream"
      && upstream.config.programs.steam.enable
      && upstream.config.programs.steam.package.drvPath != pkgs.steam.drvPath
      && !(upstream.config.programs.moon-crab.slssteam.settings ? DisableCloud)
    then
      "upstream"
    else
      ""
  );
  eval-full-steam-on = expect "full-steam-on" (
    if fullMoon.config.programs.steam.enable then "on" else ""
  );
  eval-full-ld-audit = expect "full-ld-audit" (
    # steam.override produces a new derivation: a changed drvPath
    # proves our LD_AUDIT override was applied (extraEnv is baked
    # into the FHS profile script, invisible to pure eval).
    if fullMoon.config.programs.steam.package.drvPath != pkgs.steam.drvPath then "moon" else ""
  );
  eval-full-activation = expect "full-activation" (
    if
      (fullMoon.config.system.activationScripts ? "moon-crab-luatools")
      && (fullMoon.config.system.activationScripts ? "moon-crab-slssteam-config")
      && (fullMoon.config.system.activationScripts ? "moon-crab-assella")
    then
      "present"
    else
      ""
  );
  eval-luatools-launcher = expect "luatools-launcher" (
    if
      lib.hasInfix "SLSsteam/path/steam"
        fullMoon.config.system.activationScripts."moon-crab-luatools".text
    then
      "wired"
    else
      ""
  );
  eval-bad-combo-fails = expect "bad-combo-fails" (if !badCombo.success then "rejected" else "");
  eval-cloudredirect = expect "cloudredirect" (
    if
      (cloudRedirect.config.system.activationScripts ? "moon-crab-cloudredirect")
      && (cloudRedirect.config.system.activationScripts ? "moon-crab-slssteam-config")
      && cloudRedirect.config.programs.moon-crab.slssteam.settings.DisableCloud == false
      && cloudRedirect.config.programs.steam.package.drvPath != pkgs.steam.drvPath
    then
      "present"
    else
      ""
  );
  eval-moon-no-cloudredirect = expect "moon-no-cloudredirect" (
    if
      moonNoCloudRedirect.config.programs.moon-crab.slssteam.settings.DisableCloud == true
      && (moonNoCloudRedirect.config.system.activationScripts ? "moon-crab-slssteam-config")
      && !(moonNoCloudRedirect.config.system.activationScripts ? "moon-crab-cloudredirect")
    then
      "defaulted"
    else
      ""
  );
  eval-moon-no-cloudredirect-override = expect "moon-no-cloudredirect-override" (
    if
      moonNoCloudRedirectExplicit.config.programs.moon-crab.slssteam.settings.DisableCloud == false
    then
      "overridden"
    else
      ""
  );
  eval-bad-cloudredirect-flavor = expect "bad-cloudredirect-flavor" (
    if !badCloudRedirectFlavor.success then "rejected" else ""
  );
  eval-bad-cloudredirect-no-injection = expect "bad-cloudredirect-no-injection" (
    if !badCloudRedirectNoInjection.success then "rejected" else ""
  );
  eval-bad-cloudredirect-disablecloud = expect "bad-cloudredirect-disablecloud" (
    if !badCloudRedirectDisableCloud.success then "rejected" else ""
  );
  eval-bad-cloudredirect-disablecloud-string = expect "bad-cloudredirect-disablecloud-string" (
    if !badCloudRedirectDisableCloudString.success then "rejected" else ""
  );
  eval-bare-no-defaults = expect "bare-no-defaults" (
    if
      !(bare.config.system.activationScripts ? "moon-crab-slssteam-config")
      && !(bare.config.system.activationScripts ? "moon-crab-cloudredirect")
    then
      "absent"
    else
      ""
  );
  eval-full-artitux = expect "full-artitux" (
    if
      lib.any (p: p.pname or "" == "artitux") fullArtitux.config.environment.systemPackages
      && lib.any (p: p.pname or "" == "artitux") fullArtitux.config.programs.moon-crab.steam.extraPkgs
      && fullArtitux.config.boot.extraModulePackages != [ ]
      && lib.elem "artitux_kmod" fullArtitux.config.boot.kernelModules
      && !(fullArtitux.config.programs.steam.enable or false)
    then
      "present"
    else
      ""
  );
  eval-overlay-artitux-kmod-absent = expect "overlay-artitux-kmod-absent" (
    if (pkgsWithOverlay.moon-crab ? "artitux") && !(pkgsWithOverlay.moon-crab ? "artitux-kmod") then
      "excluded"
    else
      ""
  );
  eval-artitux-kmod-host-kernel = expect "artitux-kmod-host-kernel" (
    if
      lib.any (
        p:
        (p.pname or "") == "artitux-kmod"
        && lib.hasSuffix "-${fullArtitux.config.boot.kernelPackages.kernel.version}" (p.version or "")
      ) fullArtitux.config.boot.extraModulePackages
    then
      "host-kernel"
    else
      ""
  );
  eval-artitux-steam-override = expect "artitux-steam-override" (
    if
      artituxWithSteam.config.programs.steam.enable
      && artituxWithSteam.config.programs.steam.package.drvPath != pkgs.steam.drvPath
      && lib.any (
        p: p.pname or "" == "artitux"
      ) artituxWithSteam.config.programs.moon-crab.steam.extraPkgs
    then
      "overridden"
    else
      ""
  );
  eval-artitux-manual-load = expect "artitux-manual-load" (
    if
      artituxManualLoad.config.boot.extraModulePackages != [ ]
      && !lib.elem "artitux_kmod" artituxManualLoad.config.boot.kernelModules
    then
      "manual"
    else
      ""
  );
  eval-bad-steam-off-slssteam = expect "bad-steam-off-slssteam" (
    if !badSteamOffSlssteam.success then "rejected" else ""
  );
  eval-bad-steam-off-luatools = expect "bad-steam-off-luatools" (
    if !badSteamOffLuatools.success then "rejected" else ""
  );
  eval-bad-steam-off-cloudredirect = expect "bad-steam-off-cloudredirect" (
    if !badSteamOffCloudRedirect.success then "rejected" else ""
  );
  eval-steam-off-assella = expect "steam-off-assella" (
    if steamOffAssella.success then "accepted" else ""
  );
  eval-steam-off-no-features = expect "steam-off-no-features" (
    if
      steamOffNoFeatures.success && !(steamOffNoFeaturesSystem.config.programs.steam.enable or false)
    then
      "off"
    else
      ""
  );
  eval-user-autodetect-single = expect "user-autodetect-single" (
    if
      autoDetectSingle.success
      &&
        lib.hasInfix "/home/alice"
          autoDetectSingleSystem.config.system.activationScripts."moon-crab-slssteam-config".text
    then
      "auto"
    else
      ""
  );
  eval-user-zero-moon-rejected = expect "user-zero-moon-rejected" (
    if !noUsersMoon.success then "rejected" else ""
  );
  eval-user-zero-upstream-accepted = expect "user-zero-upstream-accepted" (
    if noUsersUpstream.success then "accepted" else ""
  );
  eval-user-zero-steam-accepted = expect "user-zero-steam-accepted" (
    if noUsersSteamOnly.success then "accepted" else ""
  );
  eval-user-two-users-no-explicit-rejected = expect "user-two-users-no-explicit-rejected" (
    if !twoUsersNoExplicit.success then "rejected" else ""
  );
  eval-user-two-users-explicit = expect "user-two-users-explicit" (
    if
      twoUsersExplicit.success
      &&
        lib.hasInfix "/home/alice"
          twoUsersExplicitSystem.config.system.activationScripts."moon-crab-luatools".text
    then
      "alice"
    else
      ""
  );
  eval-user-not-normal-rejected = expect "user-not-normal-rejected" (
    if !invalidUserNotNormal.success then "rejected" else ""
  );
  eval-user-missing-rejected = expect "user-missing-rejected" (
    if !invalidUserMissing.success then "rejected" else ""
  );
  eval-user-home-empty-rejected = expect "user-home-empty-rejected" (
    if !invalidUserHome.success then "rejected" else ""
  );
  eval-luatools-service-condition = expect "luatools-service-condition" (
    if
      luatoolsService.success
      && (luatoolsServiceSystem.config.systemd.user.services ? "moon-crab-lumen")
      &&
        (luatoolsServiceSystem.config.systemd.user.services."moon-crab-lumen".unitConfig.ConditionUser
          or null
        ) == "alice"
    then
      "condition-user"
    else
      ""
  );
  eval-luatools-service-requires-enable = expect "luatools-service-requires-enable" (
    if !luatoolsServiceWithoutEnable.success then "rejected" else ""
  );
}
