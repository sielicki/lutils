#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Exercise the release script in a temporary repository with a fake gh.
set -euo pipefail
export LC_ALL=C
publish=$PWD/scripts/publish-release.sh
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir dist notes
echo example > dist/file
(cd dist && sha256sum file > SHA256SUMS)
export GITHUB_EVENT_NAME=push GITHUB_REF=refs/heads/main GITHUB_REPOSITORY=test/project
export RUNNER_TEMP=$tmp
export commit=0123456789012345678901234567890123456789
echo '## Features' > "notes/$commit.md"
cat > gh <<'MOCK'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
    "api repos/test/project/git/ref/tags/v0.1.1 --jq .object.sha") cat tag ;;
    "release view v0.1.1 --json isDraft,targetCommitish,databaseId")
        test -f state
        printf '{"isDraft":%s,"targetCommitish":"%s","databaseId":1}\n' "$(cat state)" "$commit" ;;
    "release view v0.1.1 --json databaseId --jq .databaseId") echo 1 ;;
    "release create v0.1.1 --target $commit --draft --title lutils 0.1.1 --notes-file $RUNNER_TEMP/$commit.md")
        test ! -f state
        grep -q '## Features' "$RUNNER_TEMP/$commit.md"
        grep -q SHA256SUMS "$RUNNER_TEMP/$commit.md"
        echo true > state ;;
    "release upload v0.1.1 dist/SHA256SUMS dist/file --clobber")
        test "$(cat state)" = true
        echo upload >> uploads ;;
    "api repos/test/project/releases/1 --jq "*)
        if [[ -e bad ]]; then echo mismatch; exit 0; fi
        (cd dist && sha256sum *) | awk '{print "sha256:" $1 "\t" $2}' ;;
    "api -X PATCH repos/test/project/releases/1 -F draft=false -f make_latest=legacy --jq .html_url")
        echo false > state
        echo "$commit" > tag ;;
    *) echo "Unexpected gh call $*" >&2; exit 1 ;;
esac
MOCK
chmod +x gh
export PATH=$tmp:$PATH
if GITHUB_EVENT_NAME=pull_request bash "$publish" "$commit" 0.1.1; then exit 1; fi
test ! -e state
echo another-commit > tag
if bash "$publish" "$commit" 0.1.1; then exit 1; fi
test ! -e state
rm tag
touch bad
if bash "$publish" "$commit" 0.1.1; then exit 1; fi
test "$(cat state)" = true
rm bad
bash "$publish" "$commit" 0.1.1
test "$(cat state)" = false
bash "$publish" "$commit" 0.1.1
test "$(wc -l < uploads)" -eq 2
