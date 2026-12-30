# vulnix for scripts/vulnix-scan.sh, with two changes:
#
# - vulnix 1.12.5 does not see the patches of packages built with
#   __structuredAttrs, so CVEs that nixpkgs has patched are reported as open.
#   The patch is upstream commit 3596c6974446200e7f30af0c0f60b021044d0192, which
#   came after 1.12.5. Drop it once nixpkgs has a newer release; see README
#   "Temporary workarounds".
# - vulnix looks up CVEs by the package name only, so a package that NVD lists
#   under another name is never checked. `productNames` gives it the NVD name.
#   Python packages also lose their "python3.x-" prefix. `upstreamVersions` does
#   the same for versions. This is not a workaround for a bug, so keep it when
#   the patch goes.
{vulnix}: let
  # nixpkgs name = NVD (CPE) product name. With "vendor:product", only the CVEs
  # of that vendor count; use it when other software has the same product name.
  productNames = {
    abseil-cpp = "common_libraries";
    apache-httpd = "apache:http_server";
    aws-c-io = "amazon_web_services_aws-c-io";
    aws-lc = "aws_libcrypto";
    chromium = "chrome";
    chromium-unwrapped = "chrome";
    dotnet-aspnetcore-runtime = "asp.net_core";
    dotnet-runtime = ".net";
    expat = "libexpat";
    ffmpeg-headless = "ffmpeg";
    fuse = "libfuse_project:libfuse";
    gd = "libgd";
    gh = "github:cli";
    git-lfs = "git_large_file_storage";
    gnused = "sed";
    gnutar = "gnu:tar";
    hdf5-cpp = "hdf5";
    icu4c = "international_components_for_unicode";
    jellyfin-ffmpeg = "ffmpeg";
    jinja2 = "jinja";
    krb5 = "kerberos_5";
    lcms2 = "little_cms";
    libpng-apng = "libpng";
    libselinux = "selinux";
    libtheora = "theora";
    libxfont_2 = "libxfont";
    mbedtls = "mbed_tls";
    nodejs-slim = "node.js";
    ntfs3g = "ntfs-3g";
    nvidia-x11 = "gpu_display_driver";
    openjdk-minimal-jre = "openjdk";
    pam_u2f = "pam-u2f";
    poppler-glib = "poppler";
    python3 = "python:python";
    qtbase = "qt";
    raptor2 = "raptor_rdf_syntax_library";
    sox = "sound_exchange";
    tpm2-tss = "tpm2_software_stack";
    vips = "libvips";
    vlc = "vlc_media_player";
    vscode = "visual_studio_code";
    vscodium = "visual_studio_code";
    xorg-server = "x_server";
    xvfb = "x_server";
    zstd = "zstandard";
  };

  # For packages that add something to the upstream version: a regex whose group
  # is the upstream version, which is the one to compare with NVD. The whitelist
  # still uses the full version.
  upstreamVersions = {
    jellyfin-ffmpeg = "(.+)-\\d+"; # 8.1.4-1 is ffmpeg 8.1.4
    vscodium = "(\\d+\\.\\d+\\.\\d+)\\d{4}"; # 1.143.17232 is VS Code 1.143.1
  };
in
  vulnix.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./vulnix-structured-attrs.patch];

    # JSON with only strings is also a valid Python dict.
    postPatch =
      (old.postPatch or "")
      + ''
        substituteInPlace src/vulnix/derivation.py \
          --replace-fail \
            '        c = [self.pname, underscore, ' \
            '        c = [nvd_name(self.pname)[1], self.pname, underscore, ' \
          --replace-fail \
            'nvd.affected(pname, self.version)' \
            'nvd.affected(pname, nvd_version(self.pname, self.version))' \
          --replace-fail \
            '                if vuln.cve_id not in patched_cves:' \
            '                if vuln.cve_id not in patched_cves and from_vendor(self.pname, vuln):'
        cat >> src/vulnix/derivation.py <<'EOF'


        PRODUCT_NAMES = ${builtins.toJSON productNames}
        UPSTREAM_VERSIONS = ${builtins.toJSON upstreamVersions}


        def nvd_name(pname):
            """Return the vendor ("" for any) and product that NVD uses for a package."""
            pname = re.sub(r"^python3\.\d+-", "", pname)
            vendor, _, product = PRODUCT_NAMES.get(pname, pname).rpartition(":")
            return vendor, product


        def nvd_version(pname, version):
            """Return the upstream version, which is the one that NVD uses."""
            m = re.fullmatch(UPSTREAM_VERSIONS.get(pname, "(.*)"), version)
            return m.group(1) if m else version


        def from_vendor(pname, vuln):
            vendor, product = nvd_name(pname)
            return not vendor or any(
                (n.vendor, n.product) == (vendor, product) for n in vuln.nodes
            )
        EOF
      '';
  })
