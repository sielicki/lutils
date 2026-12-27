#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Exercise the real build graph in the disposable Actions checkout.
set -euo pipefail

source_file=Lutils/True/Main.lean
helper=Lutils/True/BuildProbe.lean
test ! -e "$helper" && test ! -L "$helper" || exit 1
scratch="$(mktemp -d)"
cp "$source_file" "$scratch/original"
binding=native/shred.cpp
cp "$binding" "$scratch/binding"
cleanup() {
  cp "$scratch/original" "$source_file"
  cp "$scratch/binding" "$binding"
  rm -f "$helper"
  rm -rf "$scratch"
}
trap cleanup EXIT

bazel build //:applets --execution_log_json_file="$scratch/noop.json"
jq -es 'all(.[]; (.mnemonic | test("^(Lean|Cpp|StdbufLink)") | not))' "$scratch/noop.json"
bazel-bin/bin/true

# Editor indexes and imports come from the same action as code generation.
bazel build //:lean_ide --execution_log_json_file="$scratch/ide.json"
test -s bazel-bin/lib/Lutils/Cat/Main.olean
test -s bazel-bin/lib/Lutils/Cat/Main.ilean
jq -es 'all(.[]; .mnemonic | test("^(Lean|Cpp|StdbufLink)") | not)' "$scratch/ide.json"

# The helper must be a requested output even on a warm cache. An incidental
# file left behind by a cold link would otherwise hide a missing dependency.
if [[ "$(uname -s)" == Linux ]]; then
  bazel cquery //:applets --output=files > "$scratch/outputs"
  grep -E '/bin/lib/lutils-stdbuf\.so$' "$scratch/outputs"
  test -s bazel-bin/bin/lib/lutils-stdbuf.so
fi

# Change observable behavior. Building the entire set again must leave
# unrelated modules and links cached, and the edited binary must change.
sed -i 's/return exitOk/return exitFail/' "$source_file"
bazel build //:applets --execution_log_json_file="$scratch/edit.json"
status=0
bazel-bin/bin/true || status=$?
test "$status" -eq 1
jq -rs '.[] | [.mnemonic, .targetLabel] | @tsv' "$scratch/edit.json"
jq -es '
  map(select(.mnemonic | test("^(Lean|Cpp|StdbufLink)"))) |
  any(.[]; .mnemonic == "LeanLink") and
  all(.[]; .targetLabel | endswith("//:true") or endswith("//:Lutils.True.Main"))
' "$scratch/edit.json"

# Change the dependency graph without restarting the Bazel server. Comments
# may contain nested comments and imports that must not become dependencies.
{
  cat <<'EOF'
/- ignored /- nested -/
import Lutils.DoesNotExist
-/
import /- helper -/ Lutils.True.BuildProbe /- trailing -/ -- /-
EOF
  sed 's/return exitOk/return buildProbe/' "$scratch/original"
} > "$source_file"
for expected in 7 8; do
  printf 'def buildProbe : UInt32 := %s\n' "$expected" > "$helper"
  bazel build //:applets --execution_log_json_file="$scratch/import.json"
  status=0
  bazel-bin/bin/true || status=$?
  test "$status" -eq "$expected"
  jq -es '
    map(select(.mnemonic | test("^(Lean|Cpp|StdbufLink)"))) |
    all(.[]; .targetLabel | endswith("//:true") or endswith("//:Lutils.True.Main")
             or endswith("//:Lutils.True.BuildProbe"))
  ' "$scratch/import.json"
  echo "true followed imported BuildProbe value $status"
done

cp "$scratch/original" "$source_file"
rm "$helper"
bazel build //:true
bazel-bin/bin/true
bazel query '//:*' > "$scratch/targets"
if grep -Fx '//:Lutils.True.BuildProbe' "$scratch/targets"; then
  echo 'Deleted module still in the index' >&2
  exit 1
fi

# Editing one native binding should compile that object and relink one
# executable, even when building every applet.
sed -i 's/requires a regular file/build graph probe requires a regular file/' "$binding"
bazel build //:applets --execution_log_json_file="$scratch/native.json"
jq -es '
  map(select(.mnemonic | test("^(Lean|Cpp|StdbufLink)"))) |
  map([.mnemonic, (.targetLabel | split("//:") | last)]) | sort ==
  [["CppCompile", "native_shred"], ["LeanLink", "shred"]]
' "$scratch/native.json"
cp "$scratch/binding" "$binding"
bazel build //:shred
