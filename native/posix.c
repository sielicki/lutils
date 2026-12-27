// SPDX-License-Identifier: Apache-2.0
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

// Some systems implement fileno as a macro that dereferences its argument.
// Convert the untyped Lean external payload to a borrowed FILE pointer first.
static int handle_fd(Arg handle) {
    FILE *file = lean_get_external_data(handle);
    return fileno(file);
}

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

// readlink omits the terminator and may silently truncate a full buffer.
// Keep the target as bytes because POSIX paths need not be valid UTF-8.
Result lu_readlink(Arg path) {
    for (size_t capacity = 256; capacity <= 1024 * 1024; capacity *= 2) {
        lean_object *bytes = lean_alloc_sarray(1, 0, capacity);
        ssize_t n = readlink(lean_string_cstr(path), (char *)lean_sarray_cptr(bytes), capacity);
        if (n < 0) {
            Result error = sys_error();
            lean_dec(bytes);
            return error;
        }
        if ((size_t)n < capacity) {
            lean_sarray_set_size(bytes, (size_t)n);
            return lean_io_result_mk_ok(bytes);
        }
        lean_dec(bytes);
    }
    return failure("symbolic link target too long");
}

#include <limits.h>
#include <regex.h>

// Compile each sed substitution or address once for the lifetime of the script.
static void sed_regex_free(void *data) {
    regfree(data);
    free(data);
}

static void sed_regex_foreach(void *data, Arg visit) {} // No Lean references.
static lean_external_class sed_regex_class = {sed_regex_free, sed_regex_foreach};

Result lu_sed_compile(Arg pattern, uint8_t last_group, uint8_t extended) {
    regex_t *re = malloc(sizeof *re);
    if (!re) return failure("out of memory");
    int rc = regcomp(re, lean_string_cstr(pattern), extended ? REG_EXTENDED : 0);
    if (rc) {
        char message[256];
        regerror(rc, re, message, sizeof message);
        free(re);
        return failure(message);
    }
    if (last_group > re->re_nsub) {
        sed_regex_free(re);
        return failure("invalid back-reference in substitution");
    }
    return lean_io_result_mk_ok(lean_alloc_external(&sed_regex_class, re));
}

// Return byte offsets for the whole match followed by captures 1 through 9.
// REG_STARTEND keeps offsets relative to the original line on repeat searches.
Result lu_sed_find(Arg regex, Arg line, size_t start) {
    size_t size = lean_string_size(line) - 1;
    if (size > INT_MAX || start > size) return failure("invalid regex search range");
    regex_t *re = lean_get_external_data(regex);
    regmatch_t groups[10];
    size_t count = re->re_nsub < 9 ? re->re_nsub + 1 : 10;
    groups[0].rm_so = start;
    groups[0].rm_eo = size;
    int flags = REG_STARTEND | (start ? REG_NOTBOL : 0);
    int rc = regexec(re, lean_string_cstr(line), count, groups, flags);
    if (rc == REG_NOMATCH) return lean_io_result_mk_ok(lean_mk_empty_array());
    if (rc) return failure("regex search failed");
    lean_object *bounds = lean_alloc_array(2 * count, 2 * count);
    for (size_t i = 0; i < count; i++) {
        // An optional group that did not participate expands to the empty string.
        lean_array_set_core(bounds, 2 * i, lean_box(groups[i].rm_so < 0 ? 0 : groups[i].rm_so));
        lean_array_set_core(bounds, 2 * i + 1, lean_box(groups[i].rm_eo < 0 ? 0 : groups[i].rm_eo));
    }
    return lean_io_result_mk_ok(bounds);
}

#include <fnmatch.h>

Result lu_find_glob(Arg pattern, Arg path, uint8_t insensitive) {
    int flags = insensitive ? FNM_CASEFOLD : 0;
    int rc = fnmatch(lean_string_cstr(pattern), lean_string_cstr(path), flags);
    if (rc && rc != FNM_NOMATCH) return failure("glob match failed");
    return lean_io_result_mk_ok(lean_box(!rc));
}

Result lu_find_compile(Arg pattern, uint8_t insensitive) {
    regex_t *re = malloc(sizeof *re);
    if (!re) return failure("out of memory");
    int rc = regcomp(re, lean_string_cstr(pattern), REG_EXTENDED | (insensitive ? REG_ICASE : 0));
    if (rc) {
        char message[256];
        regerror(rc, re, message, sizeof message);
        free(re);
        return failure(message);
    }
    return lean_io_result_mk_ok(lean_alloc_external(&sed_regex_class, re));
}

Result lu_find_match(Arg regex, Arg path) {
    regmatch_t match;
    int rc = regexec(lean_get_external_data(regex), lean_string_cstr(path), 1, &match, 0);
    if (rc && rc != REG_NOMATCH) return failure("regex match failed");
    // find's -regex matches the entire path, including the starting point.
    int ok = !rc && match.rm_so == 0 && (size_t)match.rm_eo == lean_string_size(path) - 1;
    return lean_io_result_mk_ok(lean_box(ok));
}

#include <sys/stat.h>

// Publish edits by rename, so other links keep pointing to the old file.
// Never truncate the source, even when writing the replacement fails.
Result lu_sed_replace_file(Arg input, Arg name, Arg backup, Arg contents) {
    const char *path = lean_string_cstr(name), *saved = lean_string_cstr(backup);
    struct stat source;
    if (fstat(handle_fd(input), &source)) return sys_error();
    if (!S_ISREG(source.st_mode)) return failure("expected a regular input file");

    const char *base = strrchr(path, '/');
    size_t prefix = base ? (size_t)(base + 1 - path) : 0;
    char *tmp = malloc(prefix + sizeof ".sedXXXXXX");
    if (!tmp) return sys_error();
    memcpy(tmp, path, prefix);
    strcpy(tmp + prefix, ".sedXXXXXX");
    int fd = mkstemp(tmp);
    if (fd < 0) {
        Result error = sys_error();
        free(tmp);
        return error;
    }

    const uint8_t *data = lean_sarray_cptr(contents);
    size_t left = lean_sarray_size(contents);
    while (left) {
        ssize_t n = write(fd, data, left);
        if (n < 0 && errno == EINTR) continue;
        if (!n) errno = EIO;
        if (n <= 0) goto fail;
        data += n;
        left -= n;
    }
    // Never reinstall set-ID bits on modified content.
    if (fchown(fd, source.st_uid, source.st_gid) && errno != EPERM) goto fail;
    if (fchmod(fd, source.st_mode & 0777)) goto fail;
    int rc = close(fd);
    fd = -1;
    if (rc) goto fail;
    if (*saved && rename(path, saved)) goto fail;
    if (rename(tmp, path)) {
        int err = errno;
        if (*saved && rename(saved, path)) goto fail;
        errno = err;
        goto fail;
    }
    free(tmp);
    return done();
fail:;
    Result error = sys_error();
    if (fd >= 0) close(fd);
    unlink(tmp);
    free(tmp);
    return error;
}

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

#include <stdint.h>

Result lu_find_access(Arg path, uint8_t mode) {
    return lean_io_result_mk_ok(lean_box(access(lean_string_cstr(path), mode) == 0));
}

// Supplement Lean's FS.Metadata with the POSIX fields needed by -perm
// and -printf. The caller selects lstat for physical and dangling links.
Result lu_find_field(Arg path, uint8_t follow, uint8_t field) {
    struct stat st;
    const char *name = lean_string_cstr(path);
    if (follow ? stat(name, &st) : lstat(name, &st)) return sys_error();
    char buf[32];
    if (field == 'D') snprintf(buf, sizeof buf, "%llu", (unsigned long long)st.st_dev);
    else if (field == 'i') snprintf(buf, sizeof buf, "%llu", (unsigned long long)st.st_ino);
    else if (field == 'm') snprintf(buf, sizeof buf, "%o", (unsigned)(st.st_mode & 07777));
    else return number(st.st_mode & 07777);
    return text(buf);
}

#include <time.h>
#ifdef __linux__
#include <sys/sysmacros.h>
#endif

// Collect the listing fields from a single stat, leaving column widths
// and pathname escaping to the find action.
Result lu_find_listing(Arg path, uint8_t follow) {
    struct stat st;
    const char *name = lean_string_cstr(path);
    if (follow ? stat(name, &st) : lstat(name, &st)) return sys_error();
    struct tm tm;
    if (!localtime_r(&st.st_mtime, &tm)) return sys_error();
    char stamp[64];
    double age = difftime(time(NULL), st.st_mtime);
    const char *fmt = age >= -3600 && age <= 180 * 86400 ? "%b %e %H:%M" : "%b %e  %Y";
    if (!strftime(stamp, sizeof stamp, fmt, &tm)) return failure("invalid listing time");

    mode_t m = st.st_mode;
    char perms[] = "-rwxrwxrwx";
    perms[0] = S_ISDIR(m) ? 'd' : S_ISLNK(m) ? 'l' : S_ISFIFO(m) ? 'p' :
               S_ISCHR(m) ? 'c' : S_ISBLK(m) ? 'b' : S_ISSOCK(m) ? 's' : '-';
    for (int i = 0; i < 9; ++i)
        if (!(m & (0400 >> i))) perms[i + 1] = '-';
    if (m & S_ISUID) perms[3] = (m & S_IXUSR) ? 's' : 'S';
    if (m & S_ISGID) perms[6] = (m & S_IXGRP) ? 's' : 'S';
    if (m & S_ISVTX) perms[9] = (m & S_IXOTH) ? 't' : 'T';

    lean_object *fields = lean_alloc_array(8, 8);
    char buf[64];
    snprintf(buf, sizeof buf, "%llu", (unsigned long long)st.st_ino);
    lean_array_set_core(fields, 0, lean_mk_string(buf));
    unsigned long long blocks = st.st_blocks;
    if (!getenv("POSIXLY_CORRECT")) blocks = (blocks + 1) / 2;
    snprintf(buf, sizeof buf, "%llu", blocks);
    lean_array_set_core(fields, 1, lean_mk_string(buf));
    lean_array_set_core(fields, 2, lean_mk_string(perms));
    snprintf(buf, sizeof buf, "%llu", (unsigned long long)st.st_nlink);
    lean_array_set_core(fields, 3, lean_mk_string(buf));
    struct passwd *pw = getpwuid(st.st_uid);
    snprintf(buf, sizeof buf, "%u", (unsigned)st.st_uid);
    lean_array_set_core(fields, 4, lean_mk_string(pw ? pw->pw_name : buf));
    struct group *gr = getgrgid(st.st_gid);
    snprintf(buf, sizeof buf, "%u", (unsigned)st.st_gid);
    lean_array_set_core(fields, 5, lean_mk_string(gr ? gr->gr_name : buf));
#ifdef __linux__
    if (S_ISCHR(m) || S_ISBLK(m))
        snprintf(buf, sizeof buf, "%3u, %3u", major(st.st_rdev), minor(st.st_rdev));
    else
#endif
        snprintf(buf, sizeof buf, "%lld", (long long)st.st_size);
    lean_array_set_core(fields, 6, lean_mk_string(buf));
    lean_array_set_core(fields, 7, lean_mk_string(stamp));
    return lean_io_result_mk_ok(fields);
}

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

Result lu_symlink(Arg target, Arg path) {
    return symlink(lean_string_cstr(target), lean_string_cstr(path)) ? sys_error() : done();
}

// cp passes the raw readlink bytes with one trailing NUL. A collision
// leaves the existing entry intact so cp can apply its overwrite policy.
Result lu_cp_symlink(Arg target, Arg path) {
    size_t len = lean_sarray_size(target);
    const char *bytes = (const char *)lean_sarray_cptr(target);
    if (!len || bytes[len - 1]) return failure("unterminated link target");
    if (!symlink(bytes, lean_string_cstr(path))) return lean_io_result_mk_ok(lean_box(1));
    if (errno == EEXIST) return lean_io_result_mk_ok(lean_box(0));
    return sys_error();
}

Result lu_chown(Arg path, Arg owner, Arg group) {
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

Result lu_permission_bits(Arg path) {
    struct stat st;
    if (stat(lean_string_cstr(path), &st)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint32(st.st_mode & 07777));
}

Result lu_current_umask(void) {
    mode_t mask = umask(0777);
    umask(mask);
    return lean_io_result_mk_ok(lean_box_uint32(mask));
}

Result lu_chmod(Arg path, uint32_t mode) {
    return chmod(lean_string_cstr(path), mode) ? sys_error() : done();
}

// Lean's IO.FS.Handle wraps a FILE *. Match the CopyTarget constructors in
// Lutils.Shared.Copy and compare the open files, not their path spellings.
Result lu_copy_target(Arg input, Arg output, uint8_t update) {
    enum { SAME_FILE, CURRENT, REGULAR, OTHER };
    struct stat src, dst;
    if (fstat(handle_fd(input), &src) || fstat(handle_fd(output), &dst)) return sys_error();
    if (src.st_dev == dst.st_dev && src.st_ino == dst.st_ino)
        return lean_io_result_mk_ok(lean_box(SAME_FILE));
    if (update) {
#ifdef __APPLE__
        struct timespec a = src.st_mtimespec, b = dst.st_mtimespec;
#else
        struct timespec a = src.st_mtim, b = dst.st_mtim;
#endif
        if (a.tv_sec < b.tv_sec || (a.tv_sec == b.tv_sec && a.tv_nsec <= b.tv_nsec))
            return lean_io_result_mk_ok(lean_box(CURRENT));
    }
    return lean_io_result_mk_ok(lean_box(S_ISREG(dst.st_mode) ? REGULAR : OTHER));
}

// Compare rename operands without opening them or following the destination.
Result lu_mv_same_file(Arg src, Arg dst, uint8_t follow_source) {
    struct stat from, to;
    const char *name = lean_string_cstr(src);
    if (follow_source ? stat(name, &from) : lstat(name, &from)) {
        // A dangling or looping source symlink can still be moved.
        if (follow_source && (errno == ENOENT || errno == ENOTDIR || errno == ELOOP))
            return lean_io_result_mk_ok(lean_box(0));
        return sys_error();
    }
    if (lstat(lean_string_cstr(dst), &to)) return sys_error();
    return lean_io_result_mk_ok(lean_box(from.st_dev == to.st_dev && from.st_ino == to.st_ino));
}

Result lu_fifo(Arg path) {
    return mkfifo(lean_string_cstr(path), 0666) ? sys_error() : done();
}

// The applet creates directories serially. Apply -m at creation so a private
// directory is never exposed and no later chmod can follow a swapped path.
Result lu_mkdir_mode(Arg path, uint32_t mode, uint8_t parents) {
    const char *name = lean_string_cstr(path);
    mode_t saved = umask(0);
    int rc = mkdir(name, mode);
    int err = errno;
    umask(saved);
    if (rc == 0) return done();
    if (parents && err == EEXIST) {
        struct stat st;
        if (stat(name, &st) == 0 && S_ISDIR(st.st_mode)) return done();
    }
    return failure(strerror(err));
}

#include <fcntl.h>
#include <sys/statvfs.h>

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

// Preserve the pre-read stat snapshot, including nanoseconds and access time.
static void cp_stat_foreach(void *data, Arg visit) {} // No Lean references.
static lean_external_class cp_stat_class = {free, cp_stat_foreach};

static Result cp_stat_result(struct stat *st) {
    struct stat *snapshot = malloc(sizeof *snapshot);
    if (!snapshot) return failure("out of memory");
    *snapshot = *st;
    return lean_io_result_mk_ok(lean_alloc_external(&cp_stat_class, snapshot));
}

Result lu_cp_stat_path(Arg path, uint8_t follow) {
    struct stat st;
    const char *name = lean_string_cstr(path);
    if (follow ? stat(name, &st) : lstat(name, &st)) return sys_error();
    return cp_stat_result(&st);
}

Result lu_cp_stat_handle(Arg input) {
    struct stat st;
    if (fstat(handle_fd(input), &st)) return sys_error();
    return cp_stat_result(&st);
}

Result lu_cp_key(Arg source) {
    const struct stat *st = lean_get_external_data(source);
    if (st->st_nlink < 2) return text("");
    char key[48];
    snprintf(key, sizeof key, "%ju:%ju", (uintmax_t)st->st_dev, (uintmax_t)st->st_ino);
    return text(key);
}

// IO.FS.Handle wraps a FILE *. Reuse the input handle's runtime class so
// the output gets the same finalizer. Keep incomplete files private.
Result lu_cp_create(Arg input, Arg path) {
    int fd = open(lean_string_cstr(path), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (fd < 0)
        return errno == EEXIST ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
    FILE *output = fdopen(fd, "wb");
    if (!output) {
        Result error = sys_error();
        close(fd);
        return error;
    }
    lean_object *some = lean_alloc_ctor(1, 1, 0);
    lean_ctor_set(some, 0, lean_alloc_external(lean_get_external_class(input), output));
    return lean_io_result_mk_ok(some);
}

static void cp_times(const struct stat *st, struct timespec times[2]) {
#ifdef __APPLE__
    times[0] = st->st_atimespec;
    times[1] = st->st_mtimespec;
#else
    times[0] = st->st_atim;
    times[1] = st->st_mtim;
#endif
}

// Match CopyMode in Lutils.Shared.Copy.
enum cp_mode { CP_MASKED, CP_PRESERVE, CP_DEFAULTS };

static Result cp_finish_fd(int fd, const struct stat *src, uint8_t created,
                           uint8_t mode, uint8_t owner, uint8_t timestamps) {
    struct stat dst;
    if (fstat(fd, &dst)) return sys_error();
    if (!S_ISREG(dst.st_mode) && !S_ISDIR(dst.st_mode)) return done();
    if (owner && (src->st_uid != dst.st_uid || src->st_gid != dst.st_gid)) {
        if (fchown(fd, src->st_uid, src->st_gid) && errno != EPERM) return sys_error();
        if (fstat(fd, &dst)) return sys_error();
    }
    if (mode == CP_PRESERVE || created) {
        mode_t permissions = src->st_mode & 07777;
        if (mode == CP_DEFAULTS) permissions = S_ISDIR(dst.st_mode) ? 0777 : 0666;
        if (mode != CP_PRESERVE) {
            mode_t mask = umask(0777);
            umask(mask);
            permissions &= 0777 & ~mask;
        }
        // Never restore set-ID bits for a different owning user or group.
        if (src->st_uid != dst.st_uid || src->st_gid != dst.st_gid)
            permissions &= ~(S_ISUID | S_ISGID);
        if (fchmod(fd, permissions)) return sys_error();
    }
    if (timestamps) {
        struct timespec times[2];
        cp_times(src, times);
        if (futimens(fd, times)) return sys_error();
    }
    return done();
}

Result lu_cp_finish_file(Arg source, Arg output, uint8_t created,
                         uint8_t mode, uint8_t owner, uint8_t timestamps) {
    return cp_finish_fd(handle_fd(output), lean_get_external_data(source),
                        created, mode, owner, timestamps);
}

Result lu_cp_finish_dir(Arg source, Arg path, uint8_t created,
                        uint8_t mode, uint8_t owner, uint8_t timestamps) {
    if (!created && mode != CP_PRESERVE && !owner && !timestamps) return done();
    int fd = open(lean_string_cstr(path), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return sys_error();
    Result result = cp_finish_fd(fd, lean_get_external_data(source),
                                 created, mode, owner, timestamps);
    close(fd);
    return result;
}

Result lu_cp_finish_link(Arg source, Arg path, uint8_t owner, uint8_t timestamps) {
    const struct stat *src = lean_get_external_data(source);
    const char *name = lean_string_cstr(path);
    if (owner && lchown(name, src->st_uid, src->st_gid) && errno != EPERM) return sys_error();
    if (timestamps) {
        struct timespec times[2];
        cp_times(src, times);
        if (utimensat(AT_FDCWD, name, times, AT_SYMLINK_NOFOLLOW)) return sys_error();
    }
    return done();
}

#ifdef __linux__
#include <linux/fs.h>
#include <sys/ioctl.h>
#endif

Result lu_cp_clone(Arg input, Arg output) {
#ifdef FICLONE
    if (!ioctl(handle_fd(output), FICLONE, handle_fd(input)))
        return lean_io_result_mk_ok(lean_box(1));
#endif
    return lean_io_result_mk_ok(lean_box(0));
}

// Linux reports st_blocks in 512-byte units, including for symlinks.
Result lu_du_blocks(Arg path) {
    struct stat s;
    if (lstat(lean_string_cstr(path), &s)) return sys_error();
    return lean_io_result_mk_ok(lean_box_uint64((uint64_t)s.st_blocks));
}

// Keep partial copies private. Never resolve the destination path again after
// exclusive creation, even for chmod or cleanup after a failed copy.
Result lu_install_new(Arg src, Arg dest, uint32_t mode, Arg timestamps_from) {
    int input = open(lean_string_cstr(src), O_RDONLY | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (input < 0) return sys_error();
    int output = -1;
    struct stat st;
    if (fstat(input, &st)) goto error;
    if (!S_ISREG(st.st_mode)) {
        close(input);
        return failure("expected a regular file");
    }
    const char *times_from = lean_string_cstr(timestamps_from);
    if (*times_from && strcmp(times_from, lean_string_cstr(src)) && stat(times_from, &st))
        goto error;
    output = open(lean_string_cstr(dest), O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
    if (output < 0) goto error;

    char buf[65536];
    for (;;) {
        ssize_t n = read(input, buf, sizeof buf);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) goto error;
        if (!n) break;
        for (ssize_t pos = 0; pos < n; ) {
            ssize_t written = write(output, buf + pos, n - pos);
            if (written < 0 && errno == EINTR) continue;
            if (!written) errno = EIO;
            if (written <= 0) goto error;
            pos += written;
        }
    }
    if (*times_from) {
#ifdef __APPLE__
        struct timespec times[2] = {st.st_atimespec, st.st_mtimespec};
#else
        struct timespec times[2] = {st.st_atim, st.st_mtim};
#endif
        if (futimens(output, times)) goto error;
    }
    if (fchmod(output, mode)) goto error;
    close(input);
    return close(output) ? sys_error() : done();
error:;
    Result result = sys_error();
    close(input);
    if (output >= 0) close(output);
    return result;
}

Result lu_group_name(uint32_t gid) {
    struct group *g = getgrgid(gid);
    return g ? text(g->gr_name) : number(gid);
}

// None means stdin. Lean's IO.FS.Handle wraps a borrowed FILE *.
Result lu_cat_check_input(Arg handle) {
    int fd = STDIN_FILENO;
    if (!lean_is_scalar(handle)) fd = handle_fd(lean_ctor_get(handle, 0));
    struct stat in, out;
    if (fd < 0 || fstat(fd, &in) || fstat(STDOUT_FILENO, &out)) return sys_error();
    if (S_ISDIR(in.st_mode)) return failure(strerror(EISDIR));
    // An empty file or an input already at EOF cannot feed its own output.
    if (S_ISREG(out.st_mode) && in.st_dev == out.st_dev && in.st_ino == out.st_ino
        && lseek(fd, 0, SEEK_CUR) < in.st_size)
        return failure("input file is output file");
    return done();
}

// Create the private index without ever granting group or other access.
// A restrictive umask can remove owner bits. Restore them only via the fd.
Result lu_updatedb_write(Arg path, Arg entries) {
    int flags = O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC;
    int fd = open(lean_string_cstr(path), flags, 0600);
    if (fd < 0) return sys_error();
    struct stat st;
    if (fstat(fd, &st) || ((st.st_mode & 0777) != 0600 && fchmod(fd, 0600)))
        goto error;

    const uint8_t *bytes = lean_sarray_cptr(entries);
    size_t left = lean_sarray_size(entries);
    while (left) {
        ssize_t n = write(fd, bytes, left);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) {
            if (!n) errno = EIO;
            goto error;
        }
        bytes += n;
        left -= n;
    }
    return close(fd) ? sys_error() : done();
error:;
    Result error = sys_error();
    close(fd);
    return error;
}

Result lu_statvfs(Arg path) {
    struct statvfs s;
    if (statvfs(lean_string_cstr(path), &s)) return sys_error();
    char buf[128];
    snprintf(buf, sizeof buf, "%llu %llu %llu %llu", (unsigned long long)s.f_frsize,
        (unsigned long long)s.f_blocks, (unsigned long long)s.f_bfree,
        (unsigned long long)s.f_bavail);
    return text(buf);
}

// Compare identities because a bind mount of / has its own canonical path.
Result lu_rm_check_directory(Arg path) {
    struct stat dir, root;
    if (stat("/", &root) || lstat(lean_string_cstr(path), &dir)) return sys_error();
    if (!S_ISDIR(dir.st_mode)) return failure("Not a directory");
    if (dir.st_dev == root.st_dev && dir.st_ino == root.st_ino)
        return failure("refusing to remove the root directory");
    return done();
}

Result lu_truncate(Arg path, uint64_t size, uint8_t no_create) {
    const char *name = lean_string_cstr(path);
    off_t length = (off_t)size;
    if (length < 0 || (uint64_t)length != size) return failure("byte count out of range");

    // Avoid opening known special files. Recheck the actual descriptor before resizing.
    struct stat before, st;
    int flags = O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC;
    if (lstat(name, &before)) {
        if (errno != ENOENT) return sys_error();
        if (no_create) return done();
        flags |= O_CREAT | O_EXCL;
    } else if (!S_ISREG(before.st_mode) || before.st_nlink != 1) {
        return failure("requires a regular file with one link");
    }

    int fd = open(name, flags, 0666);
    if (fd < 0) return no_create && errno == ENOENT ? done() : sys_error();
    Result error;
    if (fstat(fd, &st)) error = sys_error();
    else if (!S_ISREG(st.st_mode) || st.st_nlink != 1)
        error = failure("requires a regular file with one link");
    else if (!(flags & O_CREAT) && (st.st_dev != before.st_dev || st.st_ino != before.st_ino))
        error = failure("file changed while opening");
    else if (ftruncate(fd, length)) error = sys_error();
    else return close(fd) ? sys_error() : done();
    close(fd);
    return error;
}

Result lu_sync_all(void) {
    sync();
    return done();
}

Result lu_mktemp_exclusive(Arg path, uint8_t directory) {
    const char *name = lean_string_cstr(path);
    if (directory) {
        if (mkdir(name, 0700) == 0) return lean_io_result_mk_ok(lean_box(1));
    } else {
        int fd = open(name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
        if (fd >= 0) {
            if (close(fd)) return sys_error();
            return lean_io_result_mk_ok(lean_box(1));
        }
    }
    return errno == EEXIST ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
}

#include <time.h>
#include <ctype.h>

// Parse an optional fractional part, right-padding to nanoseconds.
static int parse_fraction(const char **tail, long *ns) {
    *ns = 0;
    const char *p = *tail;
    if (*p != '.') return 1;
    p++;
    if (!isdigit((unsigned char)*p)) return 0;
    for (long unit = 100000000; unit; unit /= 10) {
        if (!isdigit((unsigned char)*p)) break;
        *ns += (*p++ - '0') * unit;
    }
    *tail = p;
    return 1;
}

// Accept Unix seconds and the ISO / stat spellings used in reproducible builds.
static int parse_timestamp(const char *s, struct timespec *out) {
    if (!strcmp(s, "now")) return clock_gettime(CLOCK_REALTIME, out) == 0;
    if (s[0] == '@') {
        // Accumulate negatively so the minimum signed value is representable.
        // Avoid host libc's C23 strtoll symbol, absent from the Lean sysroot.
        const char *p = s + 1;
        if (*p == '-' || *p == '+') p++;
        if (!isdigit((unsigned char)*p)) return 0;
        long long sec = 0;
        while (isdigit((unsigned char)*p)) {
            int digit = *p++ - '0';
            if (sec < (LLONG_MIN + digit) / 10) return 0;
            sec = sec * 10 - digit;
        }
        if (s[1] != '-') {
            if (sec == LLONG_MIN) return 0;
            sec = -sec;
        }
        if (!parse_fraction(&p, &out->tv_nsec) || *p) return 0;
        if (s[1] == '-' && out->tv_nsec) {
            if (sec == LLONG_MIN) return 0;
            sec--;
            out->tv_nsec = 1000000000 - out->tv_nsec;
        }
        out->tv_sec = sec;
        return out->tv_sec == sec;
    }
    struct tm tm = {0};
    const char *p = strptime(s, strchr(s, '/') ? "%m/%d/%Y" : "%Y-%m-%d", &tm);
    if (!p) return 0;
    if (*p == 'T' || *p == ' ') {
        p = strptime(p + 1, "%H:%M:%S", &tm);
        if (!p || tm.tm_sec > 59) return 0;
    }
    if (!parse_fraction(&p, &out->tv_nsec)) return 0;
    while (*p == ' ') p++;
    int offset = 0;
    if (!strcmp(p, "UTC")) p += 3;
    else if (*p == 'Z') p++;
    else if (*p == '-' || *p == '+') {
        int sign = *p++ == '-' ? -1 : 1;
        if (!isdigit((unsigned char)p[0]) || !isdigit((unsigned char)p[1])) return 0;
        int hours = 10 * (p[0] - '0') + p[1] - '0';
        p += 2;
        if (*p == ':') p++;
        if (!isdigit((unsigned char)p[0]) || !isdigit((unsigned char)p[1])) return 0;
        int minutes = 10 * (p[0] - '0') + p[1] - '0';
        if (hours > 23 || minutes > 59) return 0;
        p += 2;
        offset = sign * (hours * 3600 + minutes * 60);
    }
    if (*p) return 0;
    int day = tm.tm_mday;
    errno = 0;
    time_t seconds = timegm(&tm);
    if (errno || day != tm.tm_mday) return 0;
    out->tv_sec = seconds - offset;
    return 1;
}

Result lu_date_parts(Arg value) {
    struct timespec ts;
    if (!parse_timestamp(lean_string_cstr(value), &ts)) return failure("invalid timestamp");
    char buf[48];
    snprintf(buf, sizeof buf, "%lld %09ld", (long long)ts.tv_sec, ts.tv_nsec);
    return text(buf);
}

// Relative dates apply to each timestamp independently with -r.
static int shift_time(struct timespec *ts, const char *s) {
    if (!strncmp(s, "now ", 4)) s += 4;
    int sign = *s == '-' ? -1 : 1;
    if (*s == '-' || *s == '+') s++;
    if (!isdigit((unsigned char)*s)) return 0;
    int n = 0;
    while (isdigit((unsigned char)*s)) {
        n = 10 * n + *s++ - '0';
        if (n > 100000) return 0;
    }
    if (*s++ != ' ') return 0;
    struct tm tm;
    if (!gmtime_r(&ts->tv_sec, &tm)) return 0;
    if (!strcmp(s, "year") || !strcmp(s, "years")) tm.tm_year += sign * n;
    else if (!strcmp(s, "hour") || !strcmp(s, "hours")) tm.tm_hour += sign * n;
    else if (!strcmp(s, "day") || !strcmp(s, "days")) tm.tm_mday += sign * n;
    else return 0;
    errno = 0;
    ts->tv_sec = timegm(&tm);
    return !errno;
}

Result lu_touch(Arg path, Arg reference, Arg date, uint8_t no_create,
                uint8_t access, uint8_t modify) {
    const char *name = lean_string_cstr(path);
    const char *ref = lean_string_cstr(reference), *when = lean_string_cstr(date);
    struct timespec selected[2] = {{0, UTIME_NOW}, {0, UTIME_NOW}};
    if (*ref) {
        struct stat st;
        if (stat(ref, &st)) return sys_error();
#ifdef __APPLE__
        selected[0] = st.st_atimespec;
        selected[1] = st.st_mtimespec;
#else
        selected[0] = st.st_atim;
        selected[1] = st.st_mtim;
#endif
    }
    if (*when) {
        if (*when == '+' || *when == '-' || !strncmp(when, "now ", 4)) {
            if (!*ref) {
                if (clock_gettime(CLOCK_REALTIME, &selected[0])) return sys_error();
                selected[1] = selected[0];
            }
            if (!shift_time(&selected[0], when) || !shift_time(&selected[1], when))
                return failure("invalid relative timestamp");
        } else {
            if (!parse_timestamp(when, &selected[0])) return failure("invalid timestamp");
            selected[1] = selected[0];
        }
    }
    if (access != modify) selected[access ? 1 : 0].tv_nsec = UTIME_OMIT;
    const struct timespec *times = access == modify && !*ref && !*when ? NULL : selected;
    if (utimensat(AT_FDCWD, name, times, 0) == 0) return done();
    if (errno != ENOENT) return sys_error();
    if (no_create) return done();

    // Follow dangling symlinks without truncating a file created concurrently.
    int fd = open(name, O_WRONLY | O_CREAT | O_NONBLOCK | O_NOCTTY | O_CLOEXEC, 0666);
    if (fd < 0) return sys_error();
    if (futimens(fd, times)) {
        Result error = sys_error();
        close(fd);
        return error;
    }
    return close(fd) ? sys_error() : done();
}

static Result sync_path(Arg path, int (*flush)(int)) {
    int fd = open(lean_string_cstr(path), O_RDONLY | O_NONBLOCK);
    if (fd < 0) return sys_error();
    // Distinguish flush failures from open failures and preserve errno across close.
    int err = flush(fd) ? errno : 0;
    close(fd);
    if (err)
        return lean_io_result_mk_error(
            lean_mk_io_error_other_error(err, lean_mk_string(strerror(err))));
    return done();
}

Result lu_fdatasync(Arg path) {
#ifdef __APPLE__
    // Darwin provides the stronger fsync operation for data-only requests.
    return sync_path(path, fsync);
#else
    return sync_path(path, fdatasync);
#endif
}

Result lu_fsync(Arg path) {
    return sync_path(path, fsync);
}

// Reject special files before opening, then verify the opened inode before
// returning (fd, size, block size). No later operation looks the pathname up again.
Result lu_shred_open(Arg path) {
    const char *name = lean_string_cstr(path);
    struct stat before, st;
    if (lstat(name, &before)) return sys_error();
    if (!S_ISREG(before.st_mode) || before.st_nlink != 1)
        return failure("requires a regular file with one link");
    int fd = open(name, O_WRONLY | O_NOFOLLOW | O_NONBLOCK | O_NOCTTY | O_CLOEXEC);
    if (fd < 0) return sys_error();
    if (fstat(fd, &st)) {
        Result error = sys_error();
        close(fd);
        return error;
    }
    if (!S_ISREG(st.st_mode) || st.st_nlink != 1 || st.st_dev != before.st_dev ||
        st.st_ino != before.st_ino || st.st_size != before.st_size || st.st_size < 0) {
        close(fd);
        return failure("file changed while opening");
    }
    lean_object *sizes = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(sizes, 0, lean_box_uint64(st.st_size));
    lean_ctor_set(sizes, 1, lean_box_uint64(st.st_blksize > 0 ? st.st_blksize : 512));
    lean_object *pair = lean_alloc_ctor(0, 2, 0);
    lean_ctor_set(pair, 0, lean_box_uint32(fd));
    lean_ctor_set(pair, 1, sizes);
    return lean_io_result_mk_ok(pair);
}

Result lu_shred_write(uint32_t fd, uint64_t initial_size, uint64_t offset, Arg bytes) {
    size_t len = lean_sarray_size(bytes);
    for (size_t i = 0; i < len;) {
        struct stat st;
        if (fstat(fd, &st)) return sys_error();
        // Only allow growth from bytes already written in this pass, including short writes.
        uint64_t position = offset + i;
        uint64_t expected = position > initial_size ? position : initial_size;
        if (st.st_nlink != 1 || (uint64_t)st.st_size != expected)
            return failure("file changed during overwrite");
        ssize_t n = pwrite(fd, lean_sarray_cptr(bytes) + i, len - i, position);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) return sys_error();
        if (!n) return failure("short write");
        i += n;
    }
    return done();
}

Result lu_shred_sync(uint32_t fd) { return fsync(fd) ? sys_error() : done(); }
Result lu_shred_close(uint32_t fd) { return close(fd) ? sys_error() : done(); }

#include <time.h>
#ifdef __linux__
#include <utmpx.h>
#endif

Result lu_pr_timestamp(Arg path) {
    const char *name = lean_string_cstr(path);
    time_t seconds;
    if (!strcmp(name, "-")) {
        seconds = time(NULL);
        if (seconds == (time_t)-1) return sys_error();
    } else {
        struct stat st;
        if (stat(name, &st)) return sys_error();
        seconds = st.st_mtime;
    }
    struct tm local;
    char stamp[64];
    if (!localtime_r(&seconds, &local)) return sys_error();
    if (!strftime(stamp, sizeof stamp, "%Y-%m-%d %H:%M", &local))
        return failure("cannot format page timestamp");
    return text(stamp);
}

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

#include <signal.h>
#include <sys/resource.h>

Result lu_kill(uint32_t pid, uint32_t sig) {
    if (!pid || pid > INT32_MAX) return failure("expected a positive PID");
    return kill((pid_t)pid, sig) ? sys_error() : done();
}

Result lu_priority(uint32_t pid, uint32_t shifted) {
    return setpriority(PRIO_PROCESS, pid, (int)shifted - 20) ? sys_error() : done();
}

Result lu_renice_get_priority(uint32_t pid) {
    errno = 0;
    int n = getpriority(PRIO_PROCESS, pid);
    return errno ? sys_error() : number(n);
}

Result lu_nice(void) {
    return lu_renice_get_priority(0);
}

static int detach_tty(void) {
    if (signal(SIGHUP, SIG_IGN) == SIG_ERR) return -1;
    if (isatty(STDIN_FILENO)) {
        int fd = open("/dev/null", O_RDONLY);
        if (fd < 0 || dup2(fd, STDIN_FILENO) < 0) return -1;
        close(fd);
    }
    if (isatty(STDOUT_FILENO)) {
        int fd = open("nohup.out", O_WRONLY | O_CREAT | O_APPEND | O_NOFOLLOW | O_NONBLOCK, 0600);
        if (fd < 0 || dup2(fd, STDOUT_FILENO) < 0) return -1;
        close(fd);
    }
    if (isatty(STDERR_FILENO) && dup2(STDOUT_FILENO, STDERR_FILENO) < 0) return -1;
    return 0;
}

static int foreground_group(void) {
    // The new group starts in the background. Block SIGTTOU only for the handoff.
    sigset_t block, old;
    if (sigemptyset(&block) || sigaddset(&block, SIGTTOU)) return -1;
    int fd = open("/dev/tty", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;  // No controlling terminal.
    int error = 0;
    if (sigprocmask(SIG_BLOCK, &block, &old)) {
        error = errno;
    } else {
        if (tcsetpgrp(fd, getpgrp())) error = errno;
        if (sigprocmask(SIG_SETMASK, &old, NULL)) error = errno;
    }
    close(fd);
    if (!error) return 0;
    errno = error;
    return -1;
}

// Replace this process so the caller sees the requested program's status and signals.
Result lu_launch(Arg mode, Arg option, Arg args) {
    const char *op = lean_string_cstr(mode), *value = lean_string_cstr(option);
    size_t n = lean_array_size(args);
    if (n == 0) return failure("expected a command");
    char **argv = calloc(n + 1, sizeof(*argv));
    if (!argv) return sys_error();
    for (size_t i = 0; i < n; i++)
        argv[i] = (char *)lean_string_cstr(lean_array_get_core(args, i));
    if (!strcmp(op, "nice")) {
        unsigned shifted;
        if (!numeric_id(value, &shifted) || shifted > 39) {
            free(argv);
            return failure("bad priority adjustment");
        }
        errno = 0;
        if (nice((int)shifted - 20) == -1 && errno) goto error;
    } else if (!strcmp(op, "setsid")) {
        // A process group leader cannot become a session leader without forking.
        if (!strcmp(value, "fork") || getpgrp() == getpid()) {
            pid_t child = fork();
            if (child < 0) goto error;
            if (child > 0) {
                free(argv);
                return done();
            }
            // Never return to the threaded Lean runtime in the child.
            if (setsid() >= 0) execvp(argv[0], argv);
            static const char msg[] = "setsid: failed to start command in new session\n";
            ssize_t ignored = write(STDERR_FILENO, msg, sizeof msg - 1);
            (void)ignored;
            _exit(1);
        }
        if (setsid() < 0) goto error;
    } else if (!strcmp(op, "setpgid")) {
        if (setpgid(0, 0)) goto error;
        if (!strcmp(value, "foreground") && foreground_group()) goto error;
    } else if (!strcmp(op, "nohup")) {
        if (detach_tty()) goto error;
    } else if (!strcmp(op, "chroot")) {
        if (chroot(value)) goto error;
        // After changing root, never return to the runtime with a different filesystem.
        if (chdir("/")) {
            dprintf(STDERR_FILENO, "chroot: cannot chdir to root directory: %s\n", strerror(errno));
            _exit(125);
        }
        execvp(argv[0], argv);
        int err = errno;
        dprintf(STDERR_FILENO, "chroot: failed to run command '%s': %s\n", argv[0], strerror(err));
        _exit(err == ENOENT ? 127 : 126);
    } else {
        free(argv);
        return failure("unsupported launch mode");
    }
    execvp(argv[0], argv);
error:;
    Result result = sys_error();
    free(argv);
    return result;
}

#include <sys/ioctl.h>
#ifdef __linux__
#include <linux/fs.h>
#include <sys/mount.h>

static Result blockdev_error(const char *operation, const char *name) {
    char *message;
    if (asprintf(&message, "%s %s: %s", operation, name, strerror(errno)) < 0)
        return sys_error();
    Result r = failure(message);
    free(message);
    return r;
}
#endif

Result lu_blockdev(Arg query, Arg dev) {
#ifdef __linux__
    const char *op = lean_string_cstr(query);
    const char *path = lean_string_cstr(dev);
    int fd = open(path, O_RDONLY | O_NONBLOCK);
    if (fd < 0) return blockdev_error("cannot open", path);
    Result r;
    if (!strcmp(op, "--getsz")) {
        unsigned long long size;
        struct stat st;
        // Only --getsz accepts a regular file as a disk image.
        if (ioctl(fd, BLKGETSIZE64, &size) == 0)
            r = number(size / 512);
        else if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode))
            r = number(st.st_size / 512);
        else
            r = failure("could not get device size");
    } else if (!strcmp(op, "--getsize64")) {
        unsigned long long size;
        r = ioctl(fd, BLKGETSIZE64, &size)
            ? blockdev_error("ioctl error on", "BLKGETSIZE64") : number(size);
    } else {
        int ro = !strcmp(op, "--getro");
        int n;
        r = ioctl(fd, ro ? BLKROGET : BLKSSZGET, &n)
            ? blockdev_error("ioctl error on", ro ? "BLKROGET" : "BLKSSZGET") : number(n);
    }
    close(fd);
    return r;
#else
    return failure("requires Linux block device ioctls");
#endif
}

Result lu_mount_op(Arg action, Arg target) {
#ifdef __linux__
    const char *op = lean_string_cstr(action), *path = lean_string_cstr(target);
    if (!strcmp(op, "umount")) return umount(path) ? sys_error() : done();
    int freeze = !strcmp(op, "freeze");
    if (!freeze && strcmp(op, "thaw")) return failure("unknown operation");
    int fd = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    char *message;
    if (fd < 0) {
        if (asprintf(&message, "cannot open %s: %s", path, strerror(errno)) < 0)
            return sys_error();
    } else {
        int rc = ioctl(fd, freeze ? FIFREEZE : FITHAW, 0);
        int cause = errno;
        close(fd);
        if (!rc) return done();
        if (asprintf(&message, "%s: %s failed: %s", path,
                     freeze ? "freeze" : "unfreeze", strerror(cause)) < 0)
            return sys_error();
    }
    Result result = failure(message);
    free(message);
    return result;
#else
    return failure("requires Linux mount operations");
#endif
}

#include <termios.h>

Result lu_terminal(Arg request) {
    const char *op = lean_string_cstr(request);
    if (!strcmp(op, "mesg") || !strcmp(op, "y") || !strcmp(op, "n")) {
        // Return the state on success and an empty string if no stream is a tty.
        int fd = STDIN_FILENO;
        while (fd <= STDERR_FILENO && !isatty(fd)) fd++;
        if (fd > STDERR_FILENO) return text("");
        struct stat st;
        if (fstat(fd, &st)) return sys_error();
        if (!strcmp(op, "mesg")) return text((st.st_mode & (S_IWGRP | S_IWOTH)) ? "y" : "n");
        mode_t bits = st.st_mode & 0777;
        if (*op == 'y') bits |= S_IWGRP;
        else bits &= ~(S_IWGRP | S_IWOTH);
        return fchmod(fd, bits) ? sys_error() : text(op);
    }
    char buf[128];
    if (!strcmp(op, "size")) {
        struct winsize ws;
        if (ioctl(STDIN_FILENO, TIOCGWINSZ, &ws)) return sys_error();
        snprintf(buf, sizeof buf, "%u %u", ws.ws_row, ws.ws_col);
        return text(buf);
    }
    struct termios t;
    if (tcgetattr(STDIN_FILENO, &t)) return sys_error();
    if (!strcmp(op, "flags")) {
        snprintf(buf, sizeof buf, "%secho %sicanon %sisig %sixon %sopost",
            t.c_lflag & ECHO ? "" : "-", t.c_lflag & ICANON ? "" : "-",
            t.c_lflag & ISIG ? "" : "-", t.c_iflag & IXON ? "" : "-",
            t.c_oflag & OPOST ? "" : "-");
        return text(buf);
    }
    if (!strcmp(op, "echo")) t.c_lflag |= ECHO;
    else if (!strcmp(op, "-echo")) t.c_lflag &= ~ECHO;
    else if (!strcmp(op, "icanon")) t.c_lflag |= ICANON;
    else if (!strcmp(op, "-icanon")) t.c_lflag &= ~ICANON;
    else return failure("invalid terminal operation");
    return tcsetattr(STDIN_FILENO, TCSANOW, &t) ? sys_error() : text("");
}

#ifdef __linux__
#include <dlfcn.h>
#endif

// Follow the target just as acl_get_file does. The three strings match AclHeader.
Result lu_getfacl_header(Arg file) {
    struct stat st;
    if (stat(lean_string_cstr(file), &st)) return sys_error();

    lean_object *header = lean_alloc_ctor(0, 3, 0);
    char id[32];
    struct passwd *owner = getpwuid(st.st_uid);
    if (!owner) snprintf(id, sizeof id, "%u", (unsigned)st.st_uid);
    lean_ctor_set(header, 0, lean_mk_string(owner ? owner->pw_name : id));

    struct group *group = getgrgid(st.st_gid);
    if (!group) snprintf(id, sizeof id, "%u", (unsigned)st.st_gid);
    lean_ctor_set(header, 1, lean_mk_string(group ? group->gr_name : id));

    char flags[] = {
        st.st_mode & S_ISUID ? 's' : '-', st.st_mode & S_ISGID ? 's' : '-',
        st.st_mode & S_ISVTX ? 't' : '-', '\0'
    };
    lean_ctor_set(header, 2, lean_mk_string(flags));
    return lean_io_result_mk_ok(header);
}

// Load the Linux access ACL API on demand. Other utilities, including the
// rest of the filesystem tools, remain usable on hosts without libacl.
Result lu_access_acl(Arg file, Arg spec) {
#ifdef __linux__
    void *lib = dlopen("libacl.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return failure("libacl.so.1 is required");
    void *(*get_file)(const char *, int) = dlsym(lib, "acl_get_file");
    int (*set_file)(const char *, int, void *) = dlsym(lib, "acl_set_file");
    void *(*from_text)(const char *) = dlsym(lib, "acl_from_text");
    char *(*to_text)(void *, ssize_t *) = dlsym(lib, "acl_to_text");
    int (*release)(void *) = dlsym(lib, "acl_free");
    int (*valid)(void *) = dlsym(lib, "acl_valid");
    if (!get_file || !set_file || !from_text || !to_text || !release || !valid) {
        dlclose(lib);
        return failure("missing access ACL API");
    }
    const int access_type = 0x8000; // Linux ACL_TYPE_ACCESS
    const char *path = lean_string_cstr(file), *s = lean_string_cstr(spec);
    void *acl = *s ? from_text(s) : get_file(path, access_type);
    Result result;
    if (!acl) result = sys_error();
    else if (*s) {
        result = valid(acl) || set_file(path, access_type, acl) ? sys_error() : text("");
    } else {
        char *printed = to_text(acl, NULL);
        result = printed ? text(printed) : sys_error();
        if (printed) release(printed);
    }
    if (acl) release(acl);
    dlclose(lib);
    return result;
#else
    return failure("Linux access ACLs required");
#endif
}

#ifdef __linux__
#include <linux/posix_acl.h>
#endif

// chacl -l uses libacl's short format, including its escaping of qualifiers.
Result lu_chacl_text(Arg file, uint8_t is_default) {
#ifdef __linux__
    void *lib = dlopen("libacl.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return failure("libacl.so.1 is required");
    void *(*get_file)(const char *, int) = dlsym(lib, "acl_get_file");
    char *(*to_any_text)(void *, const char *, char, int) = dlsym(lib, "acl_to_any_text");
    int (*release)(void *) = dlsym(lib, "acl_free");
    if (!get_file || !to_any_text || !release) {
        dlclose(lib);
        return failure("missing ACL listing API");
    }
    Result result;
    void *acl = get_file(lean_string_cstr(file), is_default ? ACL_TYPE_DEFAULT : ACL_TYPE_ACCESS);
    if (!acl) {
        // libacl reports EACCES for default ACLs of non-directories.
        result = is_default && errno == EACCES ? text("") : sys_error();
    } else {
        const int text_abbreviate = 0x10; // libacl TEXT_ABBREVIATE
        char *printed = to_any_text(acl, NULL, ',', text_abbreviate);
        result = printed ? text(printed) : sys_error();
        if (printed) release(printed);
        release(acl);
    }
    dlclose(lib);
    return result;
#else
    return failure("Linux ACLs required");
#endif
}

// Apply a partial access ACL by tag and numeric qualifier, preserving other
// entries even if account names cannot be resolved or permissions are masked.
Result lu_modify_access_acl(Arg file, Arg spec) {
#ifdef __linux__
    void *lib = dlopen("libacl.so.1", RTLD_NOW | RTLD_LOCAL);
    if (!lib) return failure("libacl.so.1 is required");
    void *(*get_file)(const char *, int) = dlsym(lib, "acl_get_file");
    int (*set_file)(const char *, int, void *) = dlsym(lib, "acl_set_file");
    void *(*from_text)(const char *) = dlsym(lib, "acl_from_text");
    int (*release)(void *) = dlsym(lib, "acl_free");
    int (*valid)(void *) = dlsym(lib, "acl_valid");
    int (*entries)(void *) = dlsym(lib, "acl_entries");
    int (*get_entry)(void *, int, void **) = dlsym(lib, "acl_get_entry");
    int (*get_tag)(void *, int *) = dlsym(lib, "acl_get_tag_type");
    void *(*qualifier)(void *) = dlsym(lib, "acl_get_qualifier");
    int (*create_entry)(void **, void **) = dlsym(lib, "acl_create_entry");
    int (*copy_entry)(void *, void *) = dlsym(lib, "acl_copy_entry");
    int (*calc_mask)(void **) = dlsym(lib, "acl_calc_mask");
    if (!get_file || !set_file || !from_text || !release || !valid || !entries ||
        !get_entry || !get_tag || !qualifier || !create_entry || !copy_entry || !calc_mask) {
        dlclose(lib);
        return failure("missing access ACL API");
    }

    void *changes = from_text(lean_string_cstr(spec)), *acl = NULL;
    int fd = -1, explicit_mask = 0, rc;
    Result result;
    if (!changes) goto error;
    // Pin the same inode for both operations without opening it for data I/O.
    fd = open(lean_string_cstr(file), O_PATH | O_CLOEXEC);
    if (fd < 0) goto error;
    char path[64];
    snprintf(path, sizeof path, "/proc/self/fd/%d", fd);
    acl = get_file(path, ACL_TYPE_ACCESS);
    if (!acl) goto error;

    enum { FIRST = 0, NEXT = 1 };
    void *change, *entry;
    for (int step = FIRST; (rc = get_entry(changes, step, &change)) == 1; step = NEXT) {
        int tag, match;
        if (get_tag(change, &tag)) goto error;
        if (tag == ACL_MASK) explicit_mask = 1;
        id_t wanted = 0;
        if (tag == ACL_USER || tag == ACL_GROUP) {
            id_t *id = qualifier(change);
            if (!id) goto error;
            wanted = *id;
            release(id);
        }
        for (int pos = FIRST; (match = get_entry(acl, pos, &entry)) == 1; pos = NEXT) {
            int current;
            if (get_tag(entry, &current)) goto error;
            if (tag != current) continue;
            if (tag != ACL_USER && tag != ACL_GROUP) break;
            id_t *id = qualifier(entry);
            if (!id) goto error;
            int same = wanted == *id;
            release(id);
            if (same) break;
        }
        if (match < 0 || (!match && create_entry(&acl, &entry))) goto error;
        if (copy_entry(entry, change)) goto error;
    }
    if (rc < 0) goto error;
    if (!explicit_mask && entries(acl) > 3 && calc_mask(&acl)) goto error;
    if (valid(acl) || set_file(path, ACL_TYPE_ACCESS, acl)) goto error;
    result = done();
    goto cleanup;
error:
    result = sys_error();
cleanup:
    if (fd >= 0) close(fd);
    if (changes) release(changes);
    if (acl) release(acl);
    dlclose(lib);
    return result;
#else
    return failure("Linux access ACLs required");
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

#if defined(__linux__)
#include <sys/syscall.h>
#endif

// Bind the signal to a specific process before checking its name. A task
// exiting during the lookup cannot redirect the signal to a reused PID.
Result lu_signal_named(uint32_t pid, uint32_t sig, Arg name) {
#if defined(SYS_pidfd_open) && defined(SYS_pidfd_send_signal)
    if (pid <= 1 || pid > INT32_MAX) return failure("invalid PID");
    int pfd = syscall(SYS_pidfd_open, pid, 0);
    if (pfd < 0) return errno == ESRCH ? lean_io_result_mk_ok(lean_box(0)) : sys_error();
    char path[64], comm[64];
    snprintf(path, sizeof path, "/proc/%u/comm", pid);
    int fd = open(path, O_RDONLY);
    ssize_t n = fd < 0 ? -1 : read(fd, comm, sizeof comm);
    if (fd >= 0) close(fd);
    const char *target = lean_string_cstr(name);
    int matched = n > 0 && comm[n-1] == '\n' && (size_t)n == strlen(target) + 1 &&
                  !memcmp(comm, target, n - 1);
    if (matched && syscall(SYS_pidfd_send_signal, pfd, sig, NULL, 0) < 0) {
        int cause = errno;
        close(pfd);
        if (cause == ESRCH) return lean_io_result_mk_ok(lean_box(0));
        return failure(strerror(cause));
    }
    close(pfd);
    return lean_io_result_mk_ok(lean_box(matched));
#else
    return failure("requires Linux pidfd support");
#endif
}
