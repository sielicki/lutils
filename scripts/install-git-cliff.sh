#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Install the verified upstream CLI for x86-64 Linux Actions runners.
set -euo pipefail
version=2.14.2
digest=fa21e2fc70046fcfd0e43e5e4613873ab799aff3d9dc8559c00d31b270e417d0
dest=$(mktemp -d "$RUNNER_TEMP/git-cliff.XXXXXXXX")
cd "$dest"
curl -fsSL --retry 3 -o cli.tar.gz \
    "https://github.com/orhun/git-cliff/releases/download/v$version/git-cliff-$version-x86_64-unknown-linux-musl.tar.gz"
echo "$digest  cli.tar.gz" | sha256sum -c -
tar -xzf cli.tar.gz --strip-components=1 "git-cliff-$version/git-cliff"
./git-cliff --version
echo "$dest" >> "$GITHUB_PATH"
