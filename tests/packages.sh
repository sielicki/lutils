#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Inspect and unpack the two outputs without installing either on the host.
set -euo pipefail
export LC_ALL=C
deb=$1
rpm_file=$2
shift 2
work="$TEST_TMPDIR"
prefix=usr/libexec/lutils
case "$(uname -m)" in
    x86_64) deb_arch=amd64 ;;
    aarch64) deb_arch=arm64 ;;
    *) exit 1 ;;
esac

version="$(dpkg-deb -f "$deb" Version)"
test "$(dpkg-deb -f "$deb" Package)" = lutils
test "$(dpkg-deb -f "$deb" Architecture)" = "$deb_arch"
test "$(rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}' "$rpm_file")" = "lutils $version $(uname -m)"
test "$(rpm -qp --qf '%{LICENSE}' "$rpm_file")" = "Apache-2.0 AND Unicode-3.0"
printf '%s\n' /usr/share/licenses/lutils/{LICENSE,LICENSE.unicode} |
    diff -u - <(rpm -qp --licensefiles "$rpm_file" | sort)
test -z "$(rpm -qp --scripts "$rpm_file")"
dpkg-deb -f "$deb" Depends
rpm -qp --requires "$rpm_file"
readelf -dW "$@" | awk '/\(NEEDED\)/ {print $NF}' | sort -u
dpkg-deb --fsys-tarfile "$deb" | tar --numeric-owner -tvf - | awk '$2 != "0/0" {print; exit 1}'
rpm -qp --qf '[%{FILEUSERNAME}:%{FILEGROUPNAME}\n]' "$rpm_file" | awk '$0 != "root:root" {print; exit 1}'

mkdir "$work/deb" "$work/rpm"
dpkg-deb -x "$deb" "$work/deb"
rpm2cpio "$rpm_file" | (cd "$work/rpm" && cpio -idm --quiet --no-absolute-filenames)

# Inventory every entry, including the command named '[' and any unexpected
# files, links or privileged modes outside the private installation prefix.
printf '%s\n' "${@##*/}" | sort > "$work/expected"
for fmt in deb rpm; do
    root="$work/$fmt"
    find "$root" ! -type d -printf '%P\n' | sort > "$work/actual"
    case "$fmt" in
        deb) license=usr/share/doc/lutils/copyright ;;
        rpm) license=usr/share/licenses/lutils/LICENSE ;;
    esac
    notice=${license%/*}/LICENSE.unicode
    { sed "s|^|$prefix/|" "$work/expected"; printf '%s\n' "$license" "$notice"; } |
        sort | diff -u - "$work/actual"
    for file in "$root/$license" "$root/$notice"; do
        test -f "$file"
        test ! -L "$file"
        test "$(stat -c %a "$file")" = 644
    done
    cmp LICENSE "$root/$license"
    cmp LICENSE.unicode "$root/$notice"
    for file in "$@"; do
        target="$root/$prefix/${file##*/}"
        test -f "$target"
        test ! -L "$target"
        test "$(stat -c %a "$target")" = 755
        cmp "$file" "$target"
    done
    "$root/$prefix/[" yes = yes ']'
    test "$("$root/$prefix/cat" --version)" = "cat (lutils) ${version%-*}"
    echo "Verified $# standalone commands in $fmt $version"
done
