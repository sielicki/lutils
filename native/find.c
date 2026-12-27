// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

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
