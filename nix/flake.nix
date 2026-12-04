{
  description = "Standalone Home Manager profiles for Nix-supported hosts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, home-manager, ... }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "aarch64-darwin"
      ];
      profiles = import ./profiles.nix;
      pkgsFor = system: import nixpkgs { inherit system; };
      modulesFor = system:
        let
          profile = profiles.${system};
        in
        [
          ./home.nix
          ./modules/packages/common.nix
          profile.platform
        ] ++ profile.workloads;
      homeConfigurationFor = system:
        home-manager.lib.homeManagerConfiguration {
          pkgs = pkgsFor system;
          modules = modulesFor system;
        };
      homeManagerAppFor = system:
        let
          pkgs = pkgsFor system;
          homeManagerCli = pkgs.callPackage "${home-manager}/home-manager" {
            path = home-manager;
          };
        in
        {
          type = "app";
          program = "${homeManagerCli}/bin/home-manager";
          meta = {
            description = "Home Manager CLI from the locked input";
            platforms = [ system ];
          };
        };
    in
    {
      homeConfigurations = builtins.listToAttrs (map
        (system: {
          name = "sshiraki@${system}";
          value = homeConfigurationFor system;
        })
        systems);

      apps = builtins.listToAttrs (map
        (system: {
          name = system;
          value.home-manager = homeManagerAppFor system;
        })
        systems);
    };
}
