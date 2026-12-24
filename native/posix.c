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

#include <sys/stat.h>
#include <stdint.h>

static int numeric_id(const char *s, unsigned *value) {
    if (!*s) return 0;
    uint64_t n = 0;
    for (; *s; s++) {
        if (*s < '0' || *s > '9') return 0;
        n = n * 10 + (*s - '0');
        if (n >= UINT32_MAX) return 0;
    }
    *value = n;
    return 1;
}

Result lu_chown(Arg path, Arg owner, Arg group, lean_obj_arg world) {
    const char *user = lean_string_cstr(owner), *grp = lean_string_cstr(group);
    unsigned uid = -1, gid = -1;
    if (*user && !numeric_id(user, &uid)) {
        struct passwd *p = getpwnam(user);
        if (!p) return failure("unknown user");
        uid = p->pw_uid;
    }
    if (*grp && !numeric_id(grp, &gid)) {
        struct group *g = getgrnam(grp);
        if (!g) return failure("unknown group");
        gid = g->gr_gid;
    }
    return chown(lean_string_cstr(path), uid, gid) ? sys_error() : done();
}

Result lu_chmod(Arg path, uint32_t mode, lean_obj_arg world) {
    return chmod(lean_string_cstr(path), mode) ? sys_error() : done();
}

Result lu_fifo(Arg path, lean_obj_arg world) {
    return mkfifo(lean_string_cstr(path), 0666) ? sys_error() : done();
}

#include <fcntl.h>
#include <sys/statvfs.h>

Result lu_groups(lean_obj_arg world) {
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

Result lu_group_name(uint32_t gid, lean_obj_arg world) {
    struct group *g = getgrgid(gid);
    return g ? text(g->gr_name) : number(gid);
}

Result lu_statvfs(Arg path, lean_obj_arg world) {
    struct statvfs s;
    if (statvfs(lean_string_cstr(path), &s)) return sys_error();
    char buf[128];
    snprintf(buf, sizeof buf, "%llu %llu %llu %llu", (unsigned long long)s.f_frsize,
        (unsigned long long)s.f_blocks, (unsigned long long)s.f_bfree,
        (unsigned long long)s.f_bavail);
    return text(buf);
}

Result lu_sync_all(lean_obj_arg world) {
    sync();
    return done();
}

Result lu_fsync(Arg path, lean_obj_arg world) {
    int fd = open(lean_string_cstr(path), O_RDONLY | O_NONBLOCK);
    if (fd < 0) return sys_error();
    Result r = fsync(fd) ? sys_error() : done();
    close(fd);
    return r;
}

#include <time.h>
#ifdef __linux__
#include <utmpx.h>
#endif

Result lu_account_info(Arg name, lean_obj_arg world) {
    struct passwd *p = getpwnam(lean_string_cstr(name));
    if (!p) return failure("unknown user");
    char *buf;
    if (asprintf(&buf, "Login name: %s\nReal name: %s\nDirectory: %s\nShell: %s",
                 p->pw_name, p->pw_gecos, p->pw_dir, p->pw_shell) < 0) return sys_error();
    Result r = text(buf);
    free(buf);
    return r;
}

Result lu_sessions(Arg path, lean_obj_arg world) {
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

#include <signal.h>
#include <sys/resource.h>

Result lu_kill(uint32_t pid, uint32_t sig, lean_obj_arg world) {
    if (!pid || pid > INT32_MAX) return failure("expected a positive PID");
    return kill((pid_t)pid, sig) ? sys_error() : done();
}

Result lu_priority(uint32_t pid, uint32_t shifted, lean_obj_arg world) {
    return setpriority(PRIO_PROCESS, pid, (int)shifted - 20) ? sys_error() : done();
}
