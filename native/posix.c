// Small bindings for POSIX services that are not part of Lean's IO API.
// Arguments are borrowed for the duration of a call. Never keep Lean pointers.
#define _GNU_SOURCE
#include <lean/lean.h>
#include <errno.h>
#include <grp.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

typedef lean_obj_res Result;
typedef b_lean_obj_arg Arg;

static Result failure(const char *message) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

static Result sys_error(void) { return failure(strerror(errno)); }
static Result done(void) { return lean_io_result_mk_ok(lean_box(0)); }
static Result text(const char *s) { return lean_io_result_mk_ok(lean_mk_string(s)); }

static Result number(long long n) {
    char buf[32];
    snprintf(buf, sizeof buf, "%lld", n);
    return text(buf);
}

Result lu_identity(Arg field, lean_obj_arg world) {
    const char *key = lean_string_cstr(field);
    if (!strcmp(key, "login")) {
        const char *login = getlogin();
        return login ? text(login) : failure("no login name");
    }
    if (!strcmp(key, "host")) {
        char buf[16];
        snprintf(buf, sizeof buf, "%08x", (unsigned)gethostid());
        return text(buf);
    }
    if (!strcmp(key, "uid")) return number(geteuid());
    if (!strcmp(key, "gid")) return number(getegid());
    if (!strcmp(key, "user")) {
        struct passwd *p = getpwuid(geteuid());
        return p ? text(p->pw_name) : failure("unknown user ID");
    }
    if (!strcmp(key, "group")) {
        struct group *g = getgrgid(getegid());
        return g ? text(g->gr_name) : number(getegid());
    }
    return failure("unknown identity field");
}
