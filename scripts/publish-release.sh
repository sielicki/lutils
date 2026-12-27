#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
set -euo pipefail
export LC_ALL=C
[[ $GITHUB_EVENT_NAME == push && $GITHUB_REF == refs/heads/main ]]
sha=${1:?missing release SHA}
version=${2:?missing release version}
[[ $sha =~ ^[0-9a-f]{40}$ && $version =~ ^0\.1\.[1-9][0-9]*$ ]]
tag=v$version
api=repos/$GITHUB_REPOSITORY
(cd dist && sha256sum -c SHA256SUMS)
notes=$RUNNER_TEMP/$sha.md
test -s "notes/$sha.md"
cp "notes/$sha.md" "$notes"
cat >> "$notes" <<EOF

[Release commit](https://github.com/$GITHUB_REPOSITORY/commit/$sha) · [Installation and verification](https://github.com/$GITHUB_REPOSITORY/blob/$sha/docs/releases.md)

Linux archives contain static executables for x86-64 and Arm64. Packages install under \`/usr/libexec/lutils\`. Check downloads with \`SHA256SUMS\`.
EOF

# Do not move an existing tag or alter a published release on a rerun.
if previous=$(gh api "$api/git/ref/tags/$tag" --jq .object.sha 2>/dev/null); then
    test "$previous" = "$sha"
fi
if release=$(gh release view "$tag" --json isDraft,targetCommitish,databaseId 2>/dev/null); then
    [[ $(jq -r .targetCommitish <<< "$release") == "$sha" ]]
    if [[ $(jq -r .isDraft <<< "$release") == false ]]; then
        echo "$tag is already published at $sha"
        exit 0
    fi
else
    gh release create "$tag" --target "$sha" --draft --title "lutils $version" \
        --notes-file "$notes"
fi
gh release upload "$tag" dist/* --clobber
id=$(gh release view "$tag" --json databaseId --jq .databaseId)
gh api "$api/releases/$id" --jq '.assets[] | [.digest, .name] | @tsv' |
    sed 's/^sha256://' | sort > "$RUNNER_TEMP/uploaded"
(cd dist && sha256sum -- *) | awk '{print $1 "\t" $2}' | sort | diff -u - "$RUNNER_TEMP/uploaded"
gh api -X PATCH "$api/releases/$id" -F draft=false -f make_latest=legacy --jq .html_url
test "$(gh api "$api/git/ref/tags/$tag" --jq .object.sha)" = "$sha"
