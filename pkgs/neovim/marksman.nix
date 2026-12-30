# marksman, the Markdown language server, on .NET 10. nixpkgs still builds it
# for .NET 9, which has had no security fixes since November 2026. Applies only
# while nixpkgs is older than 2026-12-18, the first release made for .NET 10;
# see README "Temporary workarounds".
{
  lib,
  marksman,
  dotnetCorePackages,
}:
if lib.versionOlder marksman.version "2026-12-18"
then
  (marksman.override {
    dotnetCorePackages = dotnetCorePackages // {runtime_9_0 = dotnetCorePackages.runtime_10_0;};
  })
  .overrideAttrs (old: {
    # A .NET 9 program refuses to start on .NET 10 without this.
    dotnetFlags = (old.dotnetFlags or []) ++ ["-p:RollForward=Major"];
  })
else marksman
