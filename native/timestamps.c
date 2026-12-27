// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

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
