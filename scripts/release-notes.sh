#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
base=$(git rev-parse --verify --end-of-options "${1:?missing base}^{commit}")
tip=$(git rev-parse --verify --end-of-options "${2:?missing head}^{commit}")
# The exact range also works before tags exist and during concurrent releases.
export GIT_CLIFF__GIT__REQUIRE_CONVENTIONAL=true
git-cliff --offline --no-exec --config cliff.toml --tag-pattern '^$' \
    --strip all --tag "${3:-Changes}" "$base..$tip"
