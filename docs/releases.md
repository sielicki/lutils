<!-- SPDX-License-Identifier: Apache-2.0 -->
# Linux releases

Choose the architecture printed by `uname -m` on the target system.
[GitHub Releases](https://github.com/sielicki/lutils/releases) carries
the following files for each stable version.

| File | Contents |
| --- | --- |
| `lutils-VERSION-linux-{x86_64,aarch64}.tar.zst` | Static applets, the separate stdbuf hook and licenses |
| `lutils_VERSION-1_{amd64,arm64}.deb` | Debian package for glibc systems |
| `lutils-VERSION-1.{x86_64,aarch64}.rpm` | RPM for glibc systems |
| `lutils-bin-VERSION-1-{x86_64,aarch64}.pkg.tar.zst` | pacman package of the static applets |
| `lutils-VERSION-recipes.tar.gz` | Arch PKGBUILD, Gentoo ebuild and Manifest, Guix definition and an RPM spec for openSUSE, OBS or COPR |
| `SHA256SUMS` | Checksums for the nine uploaded files |

For example, download the matching archive and the checksum file from
the same release into an empty directory. To run without installing, use

```sh
version=0.1.1
archive="lutils-$version-linux-$(uname -m).tar.zst"
sha256sum --check --ignore-missing SHA256SUMS
mkdir -p extracted
tar --zstd -xf "$archive" -C extracted
extracted/usr/libexec/lutils/cat --version
```

The packages are unsigned. The checksum file detects damaged downloads.
See [distribution recipes](../packaging/README.md) for repackaging and
local repository instructions. Publication to GitHub leaves distribution
repositories unchanged.

## Static linking

On Linux x86-64 or Arm64 with static libc development files, GNU tar and
zstd installed, build one command or the complete release tree.

```sh
bazel build --config=static //:cat
bazel build --config=static //:applets //:linux_tar
bazel test --config=static //:linux_tar_test --test_output=all
```

The link uses the SDK's Clang, LLD and static libraries with the build
host's static glibc. The applets need no ELF interpreter or shared libraries
at startup. They require a compatible CPU and Linux kernel, and Lean reads
`/dev/urandom` at startup. Host services such as DNS and account lookup
can depend on system configuration and NSS modules. Utilities that inspect
procfs or operate on devices still need those interfaces. The separate
[stdbuf hook](stdbuf.md) runs inside a dynamically linked glibc child.
It cannot change buffering inside a static executable.

## Version allocation and retries

The [main CI workflow](../.github/workflows/ci.yml) calls the
[release workflow](../.github/workflows/release.yml) after its Linux checks
succeed on a push to `main`. The first commit introducing the workflow on
the first-parent history is `v0.1.1`. Each subsequent first-parent commit
adds one patch number. A merged PR gets one version. A push with several
first-parent commits builds each one after the push tip passes CI.
Each build stamps its own version into the CLI and package metadata in
a disposable checkout. Development builds retain the source version.

[git-cliff](https://git-cliff.org/) turns [Conventional Commits](../CONTRIBUTING.md)
into release notes. Each version covers the commits introduced since its
first parent, excluding merge messages. The plan records the generated
Markdown against that exact SHA before building. Reruns and concurrent
pushes use the same range even if another release publishes first.

Pull requests changing the release workflow or scripts exercise the build
and assembly steps without publishing. Only the publish job receives write
access. It stages a draft, checks every uploaded file against GitHub's
SHA-256 digest, then publishes the stable release for the exact commit.
Rerun failed jobs on the original push to retry. Existing releases stay
unchanged, a draft can be retried and an unrelated tag blocks publication.
A failed commit leaves a gap until a successful retry.
