{pkgs, ...}: {
  nix.extraOptions = ''
    trusted-users = root kog
  '';
  environment.systemPackages = with pkgs; [
    master.devenv # see README "Temporary workarounds"
    borgbackup
    ghostty.terminfo
  ];
}
