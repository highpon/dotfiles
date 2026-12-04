let
  workloads = [
    ./modules/workloads/development.nix
    ./modules/workloads/kubernetes.nix
    ./modules/workloads/ai.nix
    ./modules/workloads/infrastructure.nix
  ];
in
{
  "x86_64-linux" = {
    platform = ./modules/packages/linux.nix;
    inherit workloads;
  };

  "aarch64-linux" = {
    platform = ./modules/packages/linux.nix;
    inherit workloads;
  };

  "aarch64-darwin" = {
    platform = ./modules/packages/darwin.nix;
    inherit workloads;
  };
}
