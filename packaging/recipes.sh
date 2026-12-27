#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Produce distribution recipes from the two actual release archives.
set -euo pipefail
version=${1:?usage: recipes.sh VERSION ARTIFACTS OUTPUT}
assets=${2:?}
out=${3:?}
[[ $version =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || exit 2
here=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$out"/{arch,rpm,guix}
gentoo="$out/gentoo"
package="$gentoo/app-misc/lutils-bin"
mkdir -p "$package" "$gentoo"/{profiles,metadata,licenses}
printf 'lutils\n' > "$gentoo/profiles/repo_name"
printf 'masters = gentoo\nthin-manifests = true\n' > "$gentoo/metadata/layout.conf"
cp "$here/../LICENSE.unicode" "$gentoo/licenses/Unicode-3.0"
: > "$package/Manifest"
declare -A sha
for arch in x86_64 aarch64; do
    name=lutils-$version-linux-$arch.tar.zst
    file=$assets/$name
    [[ -s $file ]] || { echo "Missing $file" >&2; exit 1; }
    sha[$arch]=$(sha256sum < "$file" | cut -d' ' -f1)
    printf 'DIST %s %s BLAKE2B %s SHA512 %s\n' "$name" "$(stat -c %s "$file")" \
        "$(b2sum < "$file" | cut -d' ' -f1)" "$(sha512sum < "$file" | cut -d' ' -f1)" \
        >> "$package/Manifest"
done
render() {
    sed -e "s/@VERSION@/$version/g" -e "s/@X86@/${sha[x86_64]}/g" \
        -e "s/@ARM@/${sha[aarch64]}/g" "$here/$1.in" > "$out/$2"
}
render PKGBUILD arch/PKGBUILD
render lutils-bin.ebuild "gentoo/app-misc/lutils-bin/lutils-bin-$version.ebuild"
render lutils.spec rpm/lutils.spec
render guix.scm guix/lutils.scm
cp "$here/README.md" "$out/"
