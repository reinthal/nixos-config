# commitizen makes the releases of this repo, see README "Releases".
#
# nixpkgs has deprecated 3, and commitizen 4.19.4 asks for a version below 2 in
# its metadata, so the package does not build. It only uses the @deprecated
# decorator, which did not change. Two snapshot tests also fail with the
# pytest-regressions in nixpkgs. See README "Temporary workarounds".
{commitizen}:
commitizen.overridePythonAttrs (old: {
  pythonRelaxDeps = (old.pythonRelaxDeps or []) ++ ["deprecated"];
  disabledTests = (old.disabledTests or []) ++ ["test_breaking_change_content_v1_beta"];
})
