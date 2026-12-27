#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Small offline fixtures exercise the installers before any release is tagged.
set -euo pipefail
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
mkdir -p "$root"/{usr/libexec/lutils,usr/share/licenses/lutils,assets}
cp LICENSE LICENSE.unicode "$root/usr/share/licenses/lutils/"
cp /usr/bin/true "$root/usr/libexec/lutils/"
printf '#!/bin/sh\necho "cat (lutils) 1.2.3"\n' > "$root/usr/libexec/lutils/cat"
chmod 755 "$root/usr/libexec/lutils/cat"
for arch in aarch64 x86_64; do
    echo "$arch" > "$root/usr/libexec/lutils/arch-marker"
    tar --zstd -C "$root" -cf "$root/assets/lutils-1.2.3-linux-$arch.tar.zst" usr
done
if bash packaging/recipes.sh '../a' "$root/assets" "$root/out"; then exit 1; fi
bash packaging/recipes.sh 1.2.3 "$root/assets" "$root/out"
cd "$root"
if grep -rE '@(ARM|X86|VERSION)@' out; then exit 1; fi
(
    PV=1.2.3 DISTDIR="$root/assets" A=lutils-1.2.3-linux-x86_64.tar.zst
    ED="$root/image" WORKDIR="$root/unpack"
    mkdir -p "$WORKDIR"
    source out/gentoo/app-misc/lutils-bin/lutils-bin-1.2.3.ebuild
    die() { exit 1; }
    dodir() { mkdir -p "$ED/$1"; }
    insinto() { dest="$ED/$1"; mkdir -p "$dest"; }
    doins() { cp "$@" "$dest"; }
    cd "$WORKDIR"
    src_unpack
    src_install
    grep -Fx x86_64 "$ED/usr/libexec/lutils/arch-marker"
    test -s "$ED/usr/share/licenses/lutils/LICENSE"
)
rpmbuild -ba --nodeps --define "_topdir $root/rpmbuild" --define "_sourcedir $root/assets" out/rpm/lutils.spec
rpm -qpl rpmbuild/RPMS/x86_64/*.rpm | grep -Fx /usr/libexec/lutils/cat
rpm -qpl rpmbuild/SRPMS/*.rpm | grep -Fx lutils-1.2.3-linux-aarch64.tar.zst
cp assets/* out/arch/
docker run --rm -v "$root/out/arch:/src:ro" archlinux:base-devel bash -euc '
    useradd -m builder
    cp -r /src /tmp/build
    chown -R builder /tmp/build
    cd /tmp/build
    runuser -u builder -- makepkg --nodeps
    pacman -Qlp ./*.pkg.tar.zst | grep -F usr/libexec/lutils/cat
'
