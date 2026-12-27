#!/bin/sh
# SPDX-License-Identifier: Apache-2.0
# Match repeated runtime code across distinct executables within a 128 MiB
# window. This stays within the default decoder window of the zstd CLI.
exec zstd -q -c -6 --long=27 -T1
