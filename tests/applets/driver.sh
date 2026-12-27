#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# run.py supplies the adjacent bin symlink in a private temporary directory.
case ${1-} in
    ""|.|..|*/*) exit 2 ;;
esac
applet=$1
shift
exec "${0%/*}/bin/$applet" "$@"
