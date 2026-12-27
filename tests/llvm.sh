#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail

scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

# Fail closed when an LLVM compiler is unavailable. A silent fallback would
# make this test pass on an ordinary SDK without exercising the backend.
if bazel build --config=llvm --repo_env=LEAN_LLVM_SDK= //:true > "$scratch/missing" 2>&1; then
  echo "LLVM configuration unexpectedly accepted a missing SDK" >&2
  exit 1
fi
grep -F "Set LEAN_LLVM_SDK" "$scratch/missing"

# Cover pure code, a native dependency and shared modules in one build.
targets=(//:true //:cat //:base64)
bazel build --config=llvm "${targets[@]}" --execution_log_json_file="$scratch/build.json"
jq -es '
  map(select(.mnemonic == "LeanCompile")) as $compiles |
  map(select(.mnemonic == "LeanObject" and (.commandArgs | any(endswith(".bc"))))) as $objects |
  ($compiles | length) > 3 and
  ($compiles | length) == ($objects | length) and
  all($compiles[]; .commandArgs | index("-b") != null) and
  ([$compiles[].targetLabel] | length == (unique | length))
' "$scratch/build.json"
bazel-bin/bin/true
printf 'native\n' | bazel-bin/bin/cat | grep -Fx native
printf 'abc' | bazel-bin/bin/base64 | grep -Fx YWJj

bazel build --config=llvm "${targets[@]}" --execution_log_json_file="$scratch/noop.json"
jq -es 'all(.[]; .mnemonic | test("^(Lean|Cpp|StdbufLink)") | not)' "$scratch/noop.json"
