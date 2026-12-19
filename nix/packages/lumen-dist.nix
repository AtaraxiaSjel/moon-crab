# Lumen binary and lua/ tree built from the pinned source.
{
  lib,
  stdenv,
  fetchFromGitHub,
  pkg-config,
  lua5_4,
  curl,
  openssl,
}:
let
  v = lib.importJSON ../versions.json;
  u = v.lumen;
in
stdenv.mkDerivation {
  pname = "lumen";
  version = u.version;

  src = fetchFromGitHub {
    owner = u.owner;
    repo = u.repo;
    rev = u.rev;
    hash = u.hash;
  };

  nativeBuildInputs = [ pkg-config ];

  buildInputs = [
    lua5_4
    curl
    openssl
  ];

  buildPhase = ''
    runHook preBuild
    make bin/lumen
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out
    install -m 0755 bin/lumen $out/lumen
    cp -r lua $out/lua
    runHook postInstall
  '';

  meta = {
    description = "Lumen backend (slsteam-moon LuaTools stack)";
    homepage = "https://github.com/${u.owner}/${u.repo}";
    license = lib.licenses.unfree;
    maintainers = [ lib.maintainers.ataraxiasjel ];
    platforms = [ "x86_64-linux" ];
  };
}
