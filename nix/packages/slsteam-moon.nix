# SLSsteam fork (steamrt64 client) builder.
{
  lib,
  stdenv,
  fetchFromGitHub,
  pkg-config,
  patchelf,
  curl,
  openssl,
  luajit,
}:
let
  v = lib.importJSON ../versions.json;
  u = v.slsteam-moon;
  drv = stdenv.mkDerivation {
    pname = "slsteam-moon";
    version = u.version;

    src = fetchFromGitHub {
      owner = u.owner;
      repo = u.repo;
      rev = u.rev;
      hash = u.hash;
    };

    patches = [ ./slsteam-moon-pattern-helper.patch ];

    nativeBuildInputs = [
      pkg-config
      patchelf
    ];

    buildInputs = [
      curl
      openssl
      luajit
    ];

    postPatch = ''
      patchShebangs embed-config.sh
      substituteInPlace Makefile \
        --replace-fail \
          'LDFLAGS := -shared -Wl,--no-undefined -Wl,--as-needed -lpthread -ldl' \
          'LDFLAGS := -shared -Wl,--no-undefined -Wl,--as-needed -lpthread -ldl -Wl,--build-id'
      substituteInPlace src/pattern_refresh_ondemand.hpp \
        --replace-fail '@SLSSTEAM_PATTERN_REFRESH_HELPER@' "$out/bin/pattern-refresh"
    '';

    # SLSsteam.so is the audit object; pattern-refresh is the native host
    # helper the module runs before Steam enters bwrap.
    buildPhase = ''
      runHook preBuild
      make bin/SLSsteam.so bin/pattern-refresh
      runHook postBuild
    '';

    enableParallelBuilding = true;

    installPhase = ''
      runHook preInstall
      install -D bin/SLSsteam.so -t $out/lib/
      install -D bin/pattern-refresh -t $out/bin/
      install -D res/config.yaml -t $out/res/
      runHook postInstall
    '';

    postFixup = ''
      patchelf --remove-rpath $out/lib/SLSsteam.so
    '';

    meta = {
      description = "SLSsteam fork with a native Lua manifest importer (slsteam-moon)";
      homepage = "https://github.com/${u.owner}/${u.repo}";
      license = lib.licenses.agpl3Only;
      maintainers = [ lib.maintainers.ataraxiasjel ];
      platforms = [ "x86_64-linux" ];
    };
  };
in
drv
// {
  defaultConfig = "${drv}/res/config.yaml";
  ldAudit = "${drv}/lib/SLSsteam.so";
  patternRefresh = "${drv}/bin/pattern-refresh";
}
