# Says who is asking when the YubiKey waits for a touch, and refuses requests that
# another machine shouldn't make. Set up in home-manager/gpg/guard.nix.
{
  lib,
  stdenvNoCC,
  python3,
}:
stdenvNoCC.mkDerivation {
  name = "yubikey-guard";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.fileFilter (f: f.hasExt "py") ./.;
  };
  nativeCheckInputs = [python3];
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    python3 -m unittest -v
    runHook postCheck
  '';
  installPhase = ''
    runHook preInstall
    install -D yubikey_guard.py $out/share/yubikey-guard/yubikey_guard.py
    mkdir -p $out/bin
    cat > $out/bin/yubikey-guard <<END
    #!${stdenvNoCC.shell}
    exec ${python3}/bin/python3 -I $out/share/yubikey-guard/yubikey_guard.py "\$@"
    END
    chmod +x $out/bin/yubikey-guard
    runHook postInstall
  '';
  meta.mainProgram = "yubikey-guard";
}
