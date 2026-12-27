// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

Result lu_identity(Arg field) {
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

Result lu_groups(void) {
    int n = getgroups(0, NULL);
    if (n < 0) return sys_error();
    gid_t *ids = calloc(n + 1, sizeof(*ids));
    char *buf = calloc(n + 1, 16);
    if (!ids || !buf) { free(ids); free(buf); return failure("out of memory"); }
    int count = getgroups(n, ids);
    if (count < 0 || count > n) {
        free(ids); free(buf); return failure("cannot get group list");
    }
    gid_t primary = getegid();
    size_t used = sprintf(buf, "%u", (unsigned)primary);
    for (int i = 0; i < count; i++)
        if (ids[i] != primary) used += sprintf(buf + used, " %u", (unsigned)ids[i]);
    Result r = text(buf);
    free(buf);
    free(ids);
    return r;
}

Result lu_group_name(uint32_t gid) {
    struct group *g = getgrgid(gid);
    return g ? text(g->gr_name) : number(gid);
}

#ifdef __linux__
#include <utmpx.h>
#endif

// Short pinky needs only the name, never other GECOS fields, home or shell.
Result lu_pinky_name(Arg name) {
    struct passwd *p = getpwnam(lean_string_cstr(name));
    if (!p || !p->pw_gecos) return failure("unknown user");
    char *display = strndup(p->pw_gecos, strcspn(p->pw_gecos, ","));
    if (!display) return sys_error();
    for (char *c = display; *c; c++)
        if ((unsigned char)*c < ' ' || *c == 127) *c = '?';
    Result r = text(display);
    free(display);
    return r;
}

Result lu_account_info(Arg name) {
    struct passwd *p = getpwnam(lean_string_cstr(name));
    if (!p) return failure("unknown user");
    char *buf;
    if (asprintf(&buf, "Login name: %s\nReal name: %s\nDirectory: %s\nShell: %s",
                 p->pw_name, p->pw_gecos, p->pw_dir, p->pw_shell) < 0) return sys_error();
    Result r = text(buf);
    free(buf);
    return r;
}

// Keep the host-specific record layout here. Only RUN_LVL encodes levels
// in the PID field. A missing or incomplete record means unknown.
Result lu_runlevel(Arg path) {
#ifdef __linux__
    FILE *file = fopen(lean_string_cstr(path), "rb");
    if (file) {
        struct utmpx entry;
        while (fread(&entry, sizeof entry, 1, file) == 1) {
            if (entry.ut_type != RUN_LVL) continue;
            fclose(file);
            lean_object *some = lean_alloc_ctor(1, 1, 0);
            lean_ctor_set(some, 0, lean_box_uint32((uint32_t)entry.ut_pid));
            return lean_io_result_mk_ok(some);
        }
        fclose(file);
    }
#endif
    return lean_io_result_mk_ok(lean_box(0));
}

Result lu_sessions(Arg path) {
#ifdef __linux__
    FILE *f = fopen(lean_string_cstr(path), "rb");
    if (!f) return sys_error();
    lean_object *rows = lean_mk_empty_array();
    struct utmpx entry;
    while (fread(&entry, sizeof entry, 1, f) == 1) {
        if (entry.ut_type != USER_PROCESS || !entry.ut_user[0]) continue;
        char timestamp[32] = "?", line[512];
        time_t sec = entry.ut_tv.tv_sec;
        struct tm tm;
        if (localtime_r(&sec, &tm)) strftime(timestamp, sizeof timestamp, "%F %R", &tm);
        snprintf(line, sizeof line, "%.*s\t%.*s\t%s\t%.*s",
                 (int)sizeof entry.ut_user, entry.ut_user, (int)sizeof entry.ut_line,
                 entry.ut_line, timestamp, (int)sizeof entry.ut_host, entry.ut_host);
        for (char *c = line; *c; c++) if ((unsigned char)*c < ' ' && *c != '\t') *c = '?';
        rows = lean_array_push(rows, lean_mk_string(line));
    }
    int failed = ferror(f);
    fclose(f);
    if (failed) { lean_dec(rows); return failure("cannot read login records"); }
    return lean_io_result_mk_ok(rows);
#else
    return failure("Linux utmpx records required");
#endif
}

// Start with an explicit environment so the caller cannot select shell
// startup files through variables such as ENV, BASH_ENV or ZDOTDIR.
static Result clean_login(const struct passwd *pw, const char *shell, const char *arg0) {
    const struct { const char *name, *value; } fields[] = {
        {"HOME", pw->pw_dir}, {"USER", pw->pw_name}, {"LOGNAME", pw->pw_name},
        {"SHELL", shell}, {"TERM", getenv("TERM")}
    };
    enum { count = sizeof fields / sizeof fields[0] };
    char *env[count + 2] = {"PATH=/usr/local/bin:/usr/bin:/bin"};
    size_t n = 0;
    for (; n < count && fields[n].value; ++n) {
        if (asprintf(&env[n + 1], "%s=%s", fields[n].name, fields[n].value) < 0)
            goto error;
    }
    execle(shell, arg0, (char *)NULL, env);
error:;
    Result error = sys_error();
    while (n) free(env[n--]);
    return error;
}

// No authentication and no privileged installation. This launcher never
// changes the account, and setgid is checked by the kernel as the caller.
Result lu_account_shell(Arg mode, Arg name, Arg command) {
    if (getuid() != geteuid() || getgid() != getegid())
        return failure("refusing set-id execution");
    const char *op = lean_string_cstr(mode), *requested = lean_string_cstr(name);
    if (!strcmp(op, "group")) {
        struct group *group = getgrnam(requested);
        if (!group) {
            char *message;
            if (asprintf(&message, "group '%s' does not exist", requested) < 0)
                return sys_error();
            Result error = failure(message);
            free(message);
            return error;
        }
        if (setgid(group->gr_gid)) return sys_error();
    }
    struct passwd *pw = getpwuid(getuid());
    if (!pw) return failure("unknown current account");
    if (!strcmp(op, "primary-group")) {
        if (setgid(pw->pw_gid)) return sys_error();
    } else if (strcmp(op, "group") && strcmp(pw->pw_name, requested))
        return failure("only the current account is supported");
    const char *shell = pw->pw_shell[0] ? pw->pw_shell : "/bin/sh";
    if (!strcmp(op, "command")) {
        execl(shell, shell, "-c", lean_string_cstr(command), (char *)NULL);
    } else if (!strcmp(op, "login") || !strcmp(op, "login-preserve")) {
        if (chdir(pw->pw_dir)) return sys_error();
        const char *base = strrchr(shell, '/');
        char *arg0;
        if (asprintf(&arg0, "-%s", base ? base + 1 : shell) < 0) return sys_error();
        if (!strcmp(op, "login")) {
            Result error = clean_login(pw, shell, arg0);
            free(arg0);
            return error;
        }
        if (setenv("HOME", pw->pw_dir, 1) ||
            setenv("USER", pw->pw_name, 1) || setenv("LOGNAME", pw->pw_name, 1) ||
            setenv("SHELL", shell, 1)) { free(arg0); return sys_error(); }
        execl(shell, arg0, (char *)NULL);
        free(arg0);
    } else {
        execl(shell, shell, (char *)NULL);
    }
    return sys_error();
}
