{
  description = "Minimal moon-stack flake: SLSsteam injection (upstream or slsteam-moon), Lumen + LuaTools, CloudRedirect, ASSella, Artitux";

  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
  };

  outputs =
    { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          # Our own packages are all free, but the eval checks compare against
          # pkgs.steam (unfree), so the check closure needs the flag.
          config.allowUnfree = true;
        };

      builders = {
        slssteam = pkgs: pkgs.callPackage ./nix/packages/slssteam.nix { };
        slsteamMoon = pkgs: pkgs.callPackage ./nix/packages/slsteam-moon.nix { };
        lumenDist = pkgs: pkgs.callPackage ./nix/packages/lumen-dist.nix { };
        luatools = pkgs: pkgs.callPackage ./nix/packages/luatools.nix { };
        cloudredirectMoon = pkgs: pkgs.callPackage ./nix/packages/cloudredirect-moon.nix { };
        lumen = pkgs: pkgs.callPackage ./nix/packages/lumen.nix { };
        assella = pkgs: pkgs.callPackage ./nix/packages/assella.nix { };
        artitux = pkgs: pkgs.callPackage ./nix/packages/artitux.nix { };
        # A kernel module only makes sense against a kernelPackages set.
        artituxKmod = kernelPackages: kernelPackages.callPackage ./nix/packages/artitux-kmod.nix { };
      };

      nixosModule = {
        # Packages are built from this flake's own nixpkgs pin (follow-aware)
        # via the injected overlay; modules read them from pkgs.moon-crab.*
        # instead of taking the host system's pkgs.
        nixpkgs.overlays = [ self.overlays.default ];

        imports = [
          ./nix/modules/options.nix
          ./nix/modules/slssteam.nix
          ./nix/modules/slssteam-config.nix
          ./nix/modules/cloudredirect.nix
          ./nix/modules/luatools.nix
          ./nix/modules/assella.nix
          ./nix/modules/artitux.nix
        ];
      };
    in
    {
      packages = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          slssteam = builders.slssteam pkgs;
          slsteam-moon = builders.slsteamMoon pkgs;
          lumen = builders.lumen pkgs;
          luatools = builders.luatools pkgs;
          cloudredirect-moon = builders.cloudredirectMoon pkgs;
          lumen-dist = builders.lumenDist pkgs;
          assella = builders.assella pkgs;
          artitux = builders.artitux pkgs;
          artitux-kmod = builders.artituxKmod pkgs.linuxPackages_latest;
          default = builders.slsteamMoon pkgs;
        }
      );

      # Re-exports self.packages (built against this flake's pinned nixpkgs):
      # no second nixpkgs instance, new attribute names only. The two SLSsteam
      # LD_AUDIT libs are rebuilt from the consumer's nixpkgs (final) because
      # they are injected into the host Steam FHS process and their glibc must
      # match that Steam package. artitux-kmod is excluded entirely: an overlay
      # cannot see boot.kernelPackages, so the module builds it directly
      # against the host kernel.
      overlays.default = final: prev: {
        moon-crab =
          removeAttrs self.packages.${final.stdenv.hostPlatform.system} [
            "slssteam"
            "slsteam-moon"
            "artitux-kmod"
            "default"
          ]
          // {
            slssteam = final.callPackage ./nix/packages/slssteam.nix { };
            slsteam-moon = final.callPackage ./nix/packages/slsteam-moon.nix { };
          };
      };

      nixosModules.default = nixosModule;

      checks = forAllSystems (
        system:
        import ./nix/checks.nix {
          inherit nixpkgs self system;
          pkgs = pkgsFor system;
        }
      );

      formatter = forAllSystems (system: (pkgsFor system).nixfmt-tree);

      devShells = forAllSystems (
        system:
        let
          pkgs = pkgsFor system;
        in
        {
          default = pkgs.mkShell {
            packages = [
              pkgs.jq
              pkgs.niks3
            ];
          };
        }
      );
    };
}
