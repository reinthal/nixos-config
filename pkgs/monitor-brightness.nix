# Raises or lowers the brightness of external monitors over DDC/CI, the control
# channel in the video cable. Bound to Shift + the brightness keys in
# home-manager/framebook.nix. Needs nixos/features/ddc.nix for access.
{
  writeShellApplication,
  coreutils,
  ddcutil,
  gawk,
  gnugrep,
  util-linux,
}:
writeShellApplication {
  name = "monitor-brightness";
  runtimeInputs = [coreutils ddcutil gawk gnugrep util-linux];
  text = ''
    case "''${1:-}" in
      up) sign=+ ;;
      down) sign=- ;;
      *)
        echo "usage: monitor-brightness up|down [percent]" >&2
        exit 64
        ;;
    esac
    step="''${2:-10}"

    dir="$XDG_RUNTIME_DIR/monitor-brightness"
    mkdir -p "$dir"

    # A held key repeats faster than a monitor answers. Drop the presses that
    # come in during a change, so that they don't keep running after release.
    exec 9>"$dir/lock"
    flock -n 9 || exit 0

    # Looking for monitors takes about a second, so remember their I2C buses for
    # as long as the same connectors are in use.
    connected="$(grep -lx connected /sys/class/drm/card*-*/status || true)"
    if [ ! -s "$dir/buses" ] || [ "$(cat "$dir/connected")" != "$connected" ]; then
      echo "$connected" > "$dir/connected"
      # Only "Display <n>" blocks: the laptop panel is listed as "Invalid display".
      ddcutil detect --brief \
        | awk '/^[^ ]/ {ok = /^Display /} ok && sub(/.*I2C bus: *\/dev\/i2c-/, "")' \
        > "$dir/buses"
    fi
    if [ ! -s "$dir/buses" ]; then
      echo "no external monitor answers over DDC/CI" >&2
      exit 1
    fi

    # 10 is the code for brightness. Look again next time if a monitor fails.
    mapfile -t buses < "$dir/buses"
    for bus in "''${buses[@]}"; do
      ddcutil --bus "$bus" --noverify setvcp 10 "$sign" "$step" || rm -f "$dir/buses"
    done
  '';
}
