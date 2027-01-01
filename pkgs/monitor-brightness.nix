# Raises or lowers the brightness of external monitors over DDC/CI, the control
# channel in the video cable. Bound to Shift + the brightness keys in
# home-manager/framebook.nix. Needs nixos/features/ddc.nix for access, and the
# patched wayle in overlays/default.nix to show the new value on the screen.
{
  writeShellApplication,
  coreutils,
  ddcutil,
  gawk,
  gnugrep,
  systemd,
  util-linux,
}:
writeShellApplication {
  name = "monitor-brightness";
  runtimeInputs = [coreutils ddcutil gawk gnugrep systemd util-linux];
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

    # Looking for monitors can take about a second, so remember their I2C buses
    # and names for as long as the same monitors are connected (EDID checksum).
    connected="$(
      grep -lx connected /sys/class/drm/card*-*/status || true
      cat /sys/class/drm/card*-*/edid 2>/dev/null | cksum || true
    )"
    if [ ! -s "$dir/monitors" ] || [ "$(cat "$dir/connected")" != "$connected" ]; then
      echo "$connected" > "$dir/connected"
      # Only "Display <n>" blocks: the laptop panel is listed as "Invalid display".
      ddcutil detect --brief \
        | awk '
            /^[^ ]/ {ok = /^Display /}
            ok && sub(/.*I2C bus: *\/dev\/i2c-/, "") {bus = $0}
            ok && sub(/^ *Monitor: */, "") {split($0, id, ":"); print bus, id[2]}
          ' > "$dir/monitors"
    fi
    if [ ! -s "$dir/monitors" ]; then
      echo "no external monitor answers over DDC/CI" >&2
      exit 1
    fi

    # 10 is the code for brightness. Look again next time if a monitor fails.
    mapfile -t monitors < "$dir/monitors"
    for monitor in "''${monitors[@]}"; do
      bus="''${monitor%% *}"
      name="''${monitor#* }"
      if ! ddcutil --bus "$bus" --noverify setvcp 10 "$sign" "$step"; then
        rm -f "$dir/monitors"
        continue
      fi

      # Show what the monitor answers ("VCP 10 C <current> <maximum>") in wayle's
      # on-screen bar. The brightness is set by now, so a failure here is ignored.
      percent="$(ddcutil --bus "$bus" --brief getvcp 10 \
        | awk '$5 > 0 {printf "%d", $4 * 100 / $5}')" || continue
      [ -n "$percent" ] || continue
      busctl --user --timeout=1 call com.wayle.Shell1 /com/wayle/Shell com.wayle.Shell1 \
        OsdSlider ssd "''${name:-Monitor}" ld-sun-symbolic "$percent" >/dev/null 2>&1 || true
    done
  '';
}
