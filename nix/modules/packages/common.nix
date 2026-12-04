{ pkgs, ... }:

{
  home.packages = with pkgs; [
    fzf
    gh
    jq
    neovim
  ];
}
