#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Use a disposable checkout. Keep the version in command output and package
# metadata identical, without committing a version bump back onto main.
set -euo pipefail
[[ ${GITHUB_ACTIONS:-} == true ]]
version=${1:?missing release version}
[[ $version =~ ^0\.1\.[1-9][0-9]*$ ]]
git diff --quiet -- MODULE.bazel Lutils/Shared/Common.lean
sed -i -E "s/^(module\\(name = \"lutils\", version = )\"[0-9.]+\"/\\1\"$version\"/" MODULE.bazel
sed -i -E "s/^(def version : String := )\"[0-9.]+\"/\\1\"$version\"/" Lutils/Shared/Common.lean
grep -Fx "module(name = \"lutils\", version = \"$version\")" MODULE.bazel
grep -Fx "def version : String := \"$version\"" Lutils/Shared/Common.lean

mkdir -p dist
bazel build //:packages //:cat
bazel test //:packages_test --test_output=all
test "$(bazel-bin/bin/cat --version)" = "cat (lutils) $version"
for pkg in bazel-bin/lutils_*.deb bazel-bin/lutils-*.rpm; do
    test -s "$pkg"
    cp "$pkg" dist/
done

# Relink the same object graph. CI has already exercised the ordinary binaries.
bazel build --config=static //:applets //:linux_tar
bazel test --config=static //:linux_tar_test --test_output=all
test "$(bazel-bin/bin/cat --version)" = "cat (lutils) $version"
python3 tests/standalone.py --static
sh tests/portable.sh
bazel cquery --config=static //:applet_executables --output=files > "$RUNNER_TEMP/commands"
mapfile -t commands < "$RUNNER_TEMP/commands"
test "${#commands[@]}" -gt 0
readelf -lWd "${commands[@]}" > "$RUNNER_TEMP/elf"
if grep -E 'INTERP|NEEDED' "$RUNNER_TEMP/elf"; then exit 1; fi
cp bazel-bin/linux_tar.tar.zst "dist/lutils-$version-linux-$(uname -m).tar.zst"
ls -lh dist
