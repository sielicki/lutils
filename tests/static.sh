#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Run only in the disposable Linux packaging job.
set -euo pipefail
export LC_ALL=C
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
bazel build //:true //:cat
for command in true cat; do
    file "bazel-bin/bin/$command"
    size -A "bazel-bin/bin/$command" | sort -nrk2 | head -10
    strip -o "$scratch/$command" "bazel-bin/bin/$command"
    stat -c '%n %s' "bazel-bin/bin/$command" "$scratch/$command"
done
bazel build --config=static //:true //:cat --execution_log_json_file="$scratch/switch.json"
jq -es 'map(select(.mnemonic | test("^(Lean|Cpp)")) | .mnemonic) ==
        ["LeanStaticLink", "LeanStaticLink"]' "$scratch/switch.json"
bazel build --config=static //:applets
bazel cquery --config=static //:applet_executables --output=files > "$scratch/executables"
mapfile -t commands < "$scratch/executables"
stat -c '%s %n' "${commands[@]}" | sort -nr > "$scratch/sizes"
head -15 "$scratch/sizes"
awk '{counts[int($1/1000000)]++} END {for (i in counts) print i " MB", counts[i]}' "$scratch/sizes" | sort -n
python3 tests/standalone.py --static
sh tests/portable.sh
readelf -lWd "${commands[@]}" > "$scratch/elf"
grep -q 'File: .*/cat$' "$scratch/elf"
if grep -E 'INTERP|NEEDED' "$scratch/elf"; then
    echo "Static applets must not require an ELF loader or dynamic libraries" >&2
    exit 1
fi
# Lean seeds its runtime from the kernel random device. Provide that device
# in an otherwise empty filesystem with no dynamic loader, DSOs or SDK.
mkdir -p "$scratch/empty/dev"
sudo mknod -m 444 "$scratch/empty/dev/urandom" c 1 9
jail=(sudo chroot --userspec="$(id -u):$(id -g)" "$scratch/empty")
cp bazel-bin/bin/{cat,true,base64} "$scratch/empty/"
"${jail[@]}" /true
printf '%s\n' sample | "${jail[@]}" /cat | grep -Fx sample
printf abc | "${jail[@]}" /base64 | grep -Fx YWJj
