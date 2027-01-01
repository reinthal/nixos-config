# Lets the logged-in user change settings of external monitors, such as
# brightness, over DDC/CI. The keys are in home-manager/framebook.nix.
#
# hardware.i2c.enable would do this too, but it opens every I2C bus. The rule
# below is ddcutil's own and covers only the buses of the graphics card, which
# leaves out the mainboard's (memory, touchpad, sensors).
{pkgs, ...}: {
  boot.kernelModules = ["i2c-dev"];
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/60-ddcutil-i2c.rules" ''
      SUBSYSTEM=="i2c-dev", KERNEL=="i2c-[0-9]*", ATTRS{class}=="0x03*", TAG+="uaccess"
    '')
  ];
  environment.systemPackages = [pkgs.ddcutil];
}
