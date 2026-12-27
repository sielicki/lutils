<!-- SPDX-License-Identifier: Apache-2.0 -->
# Local distribution packages

These recipes repackage the matching x86-64 or Arm64 Linux release binary
archive. They are intended for local repositories. They install commands
in `/usr/libexec/lutils` and keep system commands in place. No install or
publication to a distribution is performed by generating the recipes.

From the project checkout, run `bash packaging/recipes.sh VERSION ASSETS OUT`
with the two matching `lutils-VERSION-linux-ARCH.tar.zst` files in ASSETS.
Use the generated directory or unpack the recipes from the same release.
Check the published checksums before building.

## Arch Linux

Run `makepkg` in `arch/` as an unprivileged user. Place the matching archive
next to the PKGBUILD for an offline build. Install the resulting package
with `pacman -U`. It conflicts with other installations of the lutils package.

## Gentoo

Register `gentoo/` as a local repository with the Gentoo tree as its master.
The category and package are `app-misc/lutils-bin`. The ebuild uses testing
keywords and the Manifest includes both release archives. For an offline
build place the appropriate archive in DISTDIR.

## Guix

Run `guix build -f guix/lutils.scm` on an x86_64-linux or aarch64-linux host.
The binaries are under `libexec/lutils` in the resulting store item. This is
a local binary package, outside the Guix distribution.

## RPM, openSUSE Build Service and COPR

Put both archives in the RPM source directory. To create a source RPM, run

```sh
rpmbuild -bs --define "_sourcedir $PWD" rpm/lutils.spec
```

Use `rpmbuild -ba` for a local binary build. For OBS, add the spec and
both sources to a package checkout and use `osc build` with a configured
openSUSE repository and architecture. For COPR, use the generated source RPM
as the build input for a project that accepts binary repacks. The spec
checks both archive hashes before extraction and uses no network at build
time. Distribution review, signing, hosting limits and publication remain
separate from the local builds.
