# vulnix 1.12.5 does not see the patches of packages built with
# __structuredAttrs, so CVEs that nixpkgs has patched are reported as open.
# The patch is upstream commit 3596c6974446200e7f30af0c0f60b021044d0192, which
# came after 1.12.5. Drop both files and use nixpkgs' vulnix once it has a newer
# release; see README "Temporary workarounds".
{vulnix}:
vulnix.overrideAttrs (old: {
  patches = (old.patches or []) ++ [./vulnix-structured-attrs.patch];
})
