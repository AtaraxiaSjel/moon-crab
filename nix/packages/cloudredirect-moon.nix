# CloudRedirect LD_PRELOAD hook + CLI for the moon stack, packaged from
# upstream's checked-in x86-64 binaries.
#
# Upstream builds these in an Ubuntu 22.04 (glibc 2.35) container with static
# minimal curl/OpenSSL so the hook matches the Steam runtime. Rebuilding from
# source is a future change; for now copy the binaries byte-for-byte (no
# patchelf, no strip) so their runtime expectations stay untouched.
{
  lib,
  stdenv,
  fetchFromGitHub,
}:
let
  v = lib.importJSON ../versions.json;
  u = v.cloudredirect-moon;
  drv = stdenv.mkDerivation {
    pname = "cloudredirect-moon";
    version = u.version;

    src = fetchFromGitHub {
      owner = u.owner;
      repo = u.repo;
      rev = u.rev;
      hash = u.hash;
    };

    dontConfigure = true;
    dontBuild = true;
    dontPatch = true;
    dontStrip = true;
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      install -D -m 0755 cloud_redirect.so $out/lib/CloudRedirect/cloud_redirect.so
      install -D -m 0755 cloud_redirect_cli $out/lib/CloudRedirect/cloud_redirect_cli
      runHook postInstall
    '';

    meta = {
      description = "CloudRedirect LD_PRELOAD hook + CLI for the moon stack (currently packages upstream prebuilt binaries)";
      homepage = "https://github.com/${u.owner}/${u.repo}";
      license = lib.licenses.mit;
      maintainers = [ lib.maintainers.ataraxiasjel ];
      platforms = [ "x86_64-linux" ];
    };
  };
in
drv
// {
  hook = "${drv}/lib/CloudRedirect/cloud_redirect.so";
  cli = "${drv}/lib/CloudRedirect/cloud_redirect_cli";
}
