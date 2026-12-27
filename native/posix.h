// SPDX-License-Identifier: Apache-2.0
// Small bindings for POSIX services that are not part of Lean's IO API.
// Arguments are borrowed for the duration of a call. Never keep Lean pointers.
#ifndef LUTILS_POSIX_H
#define LUTILS_POSIX_H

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

typedef lean_obj_res Result;
typedef b_lean_obj_arg Arg;

// Some systems implement fileno as a macro that dereferences its argument.
// Convert the untyped Lean external payload to a borrowed FILE pointer first.
static inline int handle_fd(Arg handle) {
    FILE *file = (FILE *)lean_get_external_data(handle);
    return fileno(file);
}

static inline Result failure(const char *message) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

static inline Result sys_error(void) { return failure(strerror(errno)); }
static inline Result done(void) { return lean_io_result_mk_ok(lean_box(0)); }
static inline Result text(const char *s) { return lean_io_result_mk_ok(lean_mk_string(s)); }

#endif
