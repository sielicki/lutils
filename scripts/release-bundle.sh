#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
version=${1:?missing release version}
assets=$(realpath "${2:-dist}")
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
bash packaging/recipes.sh "$version" "$assets" "$work/recipes"
tar --sort=name --owner=0 --group=0 --mtime=@0 -C "$work" -czf "$assets/lutils-$version-recipes.tar.gz" recipes

# Repack prebuilt programs. makepkg never executes target code here, so one
# runner can package both target architectures without emulation.
mkdir "$work/out"
docker run --rm -v "$assets:/archives:ro" -v "$work/recipes/arch:/recipe:ro" \
    -v "$work/out:/out" \
    archlinux:base-devel@sha256:754e5935939a70ad97ee24578ecab61bd0d04575d9d6ad0a4063bda57c825d36 bash -euc '
    useradd -m builder
    for arch in x86_64 aarch64; do
        build=/home/builder/$arch
        mkdir "$build"
        cp /recipe/PKGBUILD "$build/"
        ln -s /archives/*-linux-$arch.tar.zst "$build/"
        cp /etc/makepkg.conf "$build/config"
        echo "CARCH=$arch" >> "$build/config"
        echo "COMPRESSZST=(zstd -c -z -q -6 --long=27 -T1 -)" >> "$build/config"
        chown builder "$build"
        cd "$build"
        runuser -u builder -- makepkg --nodeps --config "$build/config"
        pacman -Qlp ./*.pkg.tar.zst > files
        grep -F usr/libexec/lutils/cat files
        bsdtar -xOf ./*-$arch.pkg.tar.zst .PKGINFO | grep -Fx "arch = $arch"
        cp ./*-$arch.pkg.tar.zst /out/
    done
'
cp "$work"/out/*.pkg.tar.zst "$assets/"
cd "$assets"
for pattern in '*.pkg.tar.zst' '*-linux-*.tar.zst'; do
    mapfile -t matches < <(compgen -G "$pattern")
    test "${#matches[@]}" -eq 2
done
for asset in *; do
    test -s "$asset"
    test "$(stat -c %s "$asset")" -lt 2147483648 || {
        echo "Release asset too large: $asset" >&2
        exit 1
    }
done
sha256sum -- * > SHA256SUMS
sha256sum -c SHA256SUMS
