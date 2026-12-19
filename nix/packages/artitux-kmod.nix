# Artitux kernel module built via kbuild modules_install.
{
  lib,
  stdenv,
  fetchFromGitHub,
  kernel,
  kernelModuleMakeFlags,
}:
let
  v = (lib.importJSON ../versions.json).artitux;
in
stdenv.mkDerivation {
  pname = "artitux-kmod";
  version = "${v.version}-${kernel.version}";

  src = fetchFromGitHub {
    owner = v.owner;
    repo = v.repo;
    rev = v.rev;
    hash = v.hash;
  };

  sourceRoot = "source/kmod";

  hardeningDisable = [ "pic" ];

  nativeBuildInputs = kernel.moduleBuildDependencies;

  makeFlags = kernelModuleMakeFlags ++ [
    "KDIR=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
  ];

  installPhase = ''
    runHook preInstall
    make -C "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build" \
      M="$PWD" \
      INSTALL_MOD_PATH="$out" \
      ${lib.escapeShellArgs kernelModuleMakeFlags} \
      modules_install
    runHook postInstall
  '';

  meta = {
    description = "artitux_kmod: per-process UMIP fixup and XCR0=0x7 kernel module for Artitux";
    homepage = "https://github.com/${v.owner}/${v.repo}";
    license = lib.licenses.gpl2Only;
    maintainers = [ lib.maintainers.ataraxiasjel ];
    platforms = [ "x86_64-linux" ];
  };
}
