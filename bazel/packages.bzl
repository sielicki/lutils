# SPDX-License-Identifier: Apache-2.0
"""Package the native standalone commands without replacing system utilities."""

load("@lean_index//:platform.bzl", "DARWIN")
load("@rules_pkg//pkg:deb.bzl", "pkg_deb")
load("@rules_pkg//pkg:mappings.bzl", "pkg_attributes", "pkg_files", "pkg_mkdirs", "strip_prefix")
load("@rules_pkg//pkg:rpm.bzl", "pkg_rpm")
load("@rules_pkg//pkg:tar.bzl", "pkg_tar")
load("@rules_shell//shell:sh_binary.bzl", "sh_binary")
load("@rules_shell//shell:sh_test.bzl", "sh_test")

_BINDIR = "/usr/libexec/lutils"
_HOMEPAGE = "https://github.com/sielicki/lutils"
_LICENSES = ["LICENSE", "LICENSE.unicode"]
_SUMMARY = "Standalone Unix utilities written in Lean"

def lutils_c_sources():
    """Package C inputs independently of the build host's objects and libraries."""
    for name, srcs in [
        ("c_sources", [":command_sources", "@lean//:lean-version"] + _LICENSES),
        ("sdk_headers", ["@lean//:headers"]),
    ]:
        pkg_files(
            name = name + "_files",
            srcs = srcs,
            strip_prefix = strip_prefix.from_root(),
            tags = ["manual"],
        )
        pkg_tar(
            name = name,
            srcs = [":" + name + "_files"],
            extension = "tar.gz",
            tags = ["manual"],
            visibility = ["//visibility:public"],
        )

def lutils_packages():
    """Expose //:deb, //:rpm and their combined //:packages target."""
    if DARWIN:
        return
    version = native.module_version()
    release = "1"
    attrs = pkg_attributes(mode = "0755", user = "root", group = "root")
    pkg_mkdirs(
        name = "package_directory",
        dirs = [_BINDIR, _BINDIR + "/lib"],
        attributes = attrs,
    )
    pkg_files(
        name = "package_commands",
        srcs = [":applet_executables"],
        prefix = _BINDIR,
        attributes = attrs,
    )
    pkg_files(
        name = "package_stdbuf_hook",
        srcs = [":stdbuf_hook"],
        prefix = _BINDIR + "/lib",
        attributes = pkg_attributes(mode = "0644", user = "root", group = "root"),
    )
    pkg_files(
        name = "deb_license",
        srcs = _LICENSES,
        prefix = "/usr/share/doc/lutils",
        renames = {"LICENSE": "copyright"},
        attributes = pkg_attributes(mode = "0644", user = "root", group = "root"),
    )
    pkg_files(
        name = "rpm_license",
        srcs = _LICENSES,
        prefix = "/usr/share/licenses/lutils",
        attributes = pkg_attributes(mode = "0644", user = "root", group = "root", rpm_filetag = "%license"),
    )
    payload = [":package_directory", ":package_commands", ":package_stdbuf_hook"]
    sh_binary(
        name = "release_zstd",
        srcs = ["packaging/compress.sh"],
        tags = ["manual"],
    )
    pkg_tar(
        name = "linux_tar",
        srcs = payload + [":rpm_license"],
        extension = "tar.zst",
        compressor = ":release_zstd",
        tags = ["manual"],
        visibility = ["//visibility:public"],
    )
    pkg_tar(
        name = "deb_data",
        srcs = payload + [":deb_license"],
        # A gzip window cannot reach shared runtime code in adjacent commands.
        extension = "tar.zst",
        compressor = ":release_zstd",
        tags = ["manual"],
    )
    pkg_deb(
        name = "deb",
        package = "lutils",
        version = version + "-" + release,
        architecture = select({
            "@platforms//cpu:x86_64": "amd64",
            "@platforms//cpu:aarch64": "arm64",
        }),
        data = ":deb_data",
        maintainer = "Nicholas Sielicki <opensource@nslick.com>",
        homepage = _HOMEPAGE,
        description = _SUMMARY,
        section = "utils",
        depends = ["libc6"],
        tags = ["manual"],
        visibility = ["//visibility:public"],
    )
    pkg_rpm(
        name = "rpm",
        package_name = "lutils",
        version = version,
        release = release,
        architecture = select({
            "@platforms//cpu:x86_64": "x86_64",
            "@platforms//cpu:aarch64": "aarch64",
        }),
        srcs = payload + [":rpm_license"],
        license = "Apache-2.0 AND Unicode-3.0",
        summary = _SUMMARY,
        description = _SUMMARY,
        url = _HOMEPAGE,
        source_date_epoch = 946684800,
        # XZ preset 7 uses a 16 MiB dictionary across consecutive applets.
        binary_payload_compression = "w7.xzdio",
        defines = {
            # leanc already strips each executable. Preserve its exact bytes.
            "__os_install_post": "%{nil}",
            "_build_id_links": "none",
            "_buildhost": "bazel",
            "use_source_date_epoch_as_buildtime": "1",
        },
        tags = ["manual"],
        visibility = ["//visibility:public"],
    )
    native.filegroup(
        name = "packages",
        srcs = [":deb", ":rpm"],
        tags = ["manual"],
        visibility = ["//visibility:public"],
    )
    sh_test(
        name = "linux_tar_test",
        srcs = ["tests/linux_tar.sh"],
        args = ["$(rootpath :linux_tar)", "$(rootpath :stdbuf_hook)", "$(rootpaths :applet_executables)"],
        data = _LICENSES + [":linux_tar", ":stdbuf_hook", ":applet_executables"],
        tags = ["manual", "external", "no-remote-exec"],
    )
    sh_test(
        name = "packages_test",
        srcs = ["tests/packages.sh"],
        args = ["$(rootpath :deb)", "$(rootpath :rpm)", "$(rootpath :stdbuf_hook)", "$(rootpaths :applet_executables)"],
        data = _LICENSES + [":deb", ":rpm", ":stdbuf_hook", ":applet_executables"],
        tags = ["manual", "external", "no-remote-exec"],
    )
