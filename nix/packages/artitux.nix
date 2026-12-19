# Artitux.so and launcher built via upstream xtask/install.sh.
{
  lib,
  stdenv,
  fetchFromGitHub,
  rustPlatform,
  cargo,
  rustc,
  coreutils,
  util-linux,
}:
let
  v = (lib.importJSON ../versions.json).artitux;
in
stdenv.mkDerivation {
  pname = "artitux";
  version = v.version;

  # Keep the upstream #!/bin/sh shebang: the fixup-patched store-bash
  # interpreter fails to start inside the steam runtime containers.
  dontPatchShebangs = true;

  src = fetchFromGitHub {
    owner = v.owner;
    repo = v.repo;
    rev = v.rev;
    hash = v.hash;
  };

  # No extra hash to maintain
  cargoDeps = rustPlatform.importCargoLock {
    lockFile = ./artitux-cargo.lock;
  };

  nativeBuildInputs = [
    rustPlatform.cargoSetupHook
    cargo
    rustc
    util-linux
  ];

  buildPhase = ''
    runHook preBuild
    cargo xtask build --output Artitux.so
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    install -Dm644 Artitux.so -t $out/lib/

    # Generate the launcher with the upstream install.sh: pin the version,
    # answer its single "download" from the just-built library, then point
    # the generated script at the store path.
    mkdir -p shim artitux-home
    cat > shim/curl <<'SHIM'
    #!${stdenv.shell}
    out=
    prev=
    url=
    for arg in "$@"; do
      case "$arg" in
        http://*|https://*) url=$arg ;;
      esac
      if [ "$prev" = "-o" ]; then out=$arg; fi
      prev=$arg
    done
    if [ -n "$out" ]; then
      cp "$ARTITUX_SHIM_LIB" "$out"
      exit 0
    fi
    # The installer verifies the download against the release manifest; the
    # library here is built locally, so answer with its own digest and size.
    case "$url" in
      *.manifest)
        digest=$(sha256sum < "$ARTITUX_SHIM_LIB")
        digest=''${digest%% *}
        size=$(stat -c %s "$ARTITUX_SHIM_LIB")
        printf '%s %s\n' "$digest" "$size"
        ;;
      *)
        echo "artitux: unexpected curl without -o: $*" >&2
        exit 2
        ;;
    esac
    SHIM
    chmod +x shim/curl
    export ARTITUX_SHIM_LIB=$PWD/Artitux.so
    export ARTITUX_VERSION=${v.tag}
    export HOME=$PWD/artitux-home
    export PATH=$PWD/shim:$PATH
    # The sandbox /bin/sh is static, so it ignores LD_PRELOAD and the
    # installer's load test cannot pass; run that one test with bash.
    sed -i '/LD_PRELOAD="\$tmp_lib"/ s|/bin/sh|${stdenv.shell}|' install.sh
    bash install.sh
    # v1.1.10 pins the library under releases/<digest>/ and derives lib_dir
    # from that path; the Nix store has a single stable lib path.
    digest=$(sha256sum < Artitux.so)
    digest=''${digest%% *}
    if grep -qF "lib='$HOME/.local/share/artitux/releases/$digest/Artitux.so'" \
         artitux-home/.local/bin/artitux; then
      old_lib="lib='$HOME/.local/share/artitux/releases/$digest/Artitux.so'"
    else
      old_lib="lib='$HOME/.local/share/artitux/Artitux.so'"
    fi
    substituteInPlace artitux-home/.local/bin/artitux \
      --replace-fail "$old_lib" "lib='$out/lib/Artitux.so'" \
      --replace-fail "/bin/true" "${coreutils}/bin/true"
    if grep -q '^lib_dir=' artitux-home/.local/bin/artitux; then
      sed -i "s|^lib_dir=.*|lib_dir='$out/lib'|" artitux-home/.local/bin/artitux
    fi
    install -Dm755 artitux-home/.local/bin/artitux -t $out/bin/
    runHook postInstall
  '';

  # fixup strips the library and shrinks its RPATH after installPhase, which
  # changes the digest the launcher checks itself against.
  postFixup = ''
    if grep -q '^digest=' $out/bin/artitux; then
      digest=$(sha256sum < $out/lib/Artitux.so)
      digest=''${digest%% *}
      old=$(grep -m1 '^digest=' $out/bin/artitux)
      substituteInPlace $out/bin/artitux --replace-fail "$old" "digest='$digest'"
    fi
  '';

  meta = {
    description = "LD_PRELOAD runtime for Artifact releases: Artitux.so plus its launcher";
    homepage = "https://github.com/${v.owner}/${v.repo}";
    license = lib.licenses.agpl3Only;
    maintainers = [ lib.maintainers.ataraxiasjel ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "artitux";
  };
}
