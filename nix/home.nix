{ config, lib, pkgs, ... }:

{
  home.username = "sshiraki";
  home.homeDirectory =
    if pkgs.stdenv.hostPlatform.isDarwin then "/Users/sshiraki" else "/home/sshiraki";
  home.stateVersion = "26.11";

  nix.assumeXdg = false;

  assertions = [
    {
      assertion =
        config.home.profileDirectory == "${config.home.homeDirectory}/.nix-profile";
      message = "Home Manager must use the legacy ~/.nix-profile location.";
    }
  ];
}
