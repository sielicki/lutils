// SPDX-License-Identifier: Apache-2.0
// Small bindings for POSIX services that are not part of Lean's IO API.
// Arguments are borrowed for the duration of a call. Never keep Lean pointers.
#pragma once

#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <lean/lean.h>
#include <errno.h>
#include <grp.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <limits.h>
#include <stdint.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <time.h>

using Result = lean_obj_res;
using Arg = b_lean_obj_arg;

// Some systems implement fileno as a macro that dereferences its argument.
// Convert the untyped Lean external payload to a borrowed FILE pointer first.
inline int handle_fd(Arg handle) noexcept {
    auto *file = static_cast<FILE *>(lean_get_external_data(handle));
    return fileno(file);
}

inline Result failure(const char *message) noexcept {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

inline Result sys_error() noexcept { return failure(strerror(errno)); }
inline Result done() noexcept { return lean_io_result_mk_ok(lean_box(0)); }
inline Result text(const char *s) noexcept { return lean_io_result_mk_ok(lean_mk_string(s)); }
