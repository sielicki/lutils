#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
targets=(//:true //:cat)
bazel build --repo_env=LUTILS_LINKER=sdk "${targets[@]}"
for name in true cat; do
  readelf -p .comment "bazel-bin/bin/$name" > "$scratch/$name"
  if grep -i mold "$scratch/$name"; then
    echo "SDK link unexpectedly used mold" >&2
    exit 1
  fi
done

# The linker changes the two final actions, never the shared objects.
bazel build "${targets[@]}" --execution_log_json_file="$scratch/auto.json"
jq -es '
  map(select(.mnemonic | test("^(Lean|Cpp|StdbufLink)")) | .mnemonic) | sort ==
  ["LeanLink", "LeanLink"]
' "$scratch/auto.json"
for name in true cat; do
  readelf -p .comment "bazel-bin/bin/$name" | grep -i mold
done
bazel-bin/bin/true
printf 'linked\n' | bazel-bin/bin/cat | grep -Fx linked

# Explicit selection of the same executable should hit the action cache.
bazel build --repo_env=LUTILS_LINKER=mold "${targets[@]}" --execution_log_json_file="$scratch/reuse.json"
jq -es 'all(.[]; .mnemonic | test("^(Lean|Cpp|StdbufLink)") | not)' "$scratch/reuse.json"
