// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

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

// Match raw archive names without converting invalid UTF-8 to replacement characters.
Result lu_cpio_glob(Arg pattern, Arg name) {
    size_t len = lean_sarray_size(name);
    const char *bytes = (const char *)lean_sarray_cptr(name);
    if (!len || bytes[len - 1] || memchr(bytes, 0, len - 1))
        return failure("invalid member name");
    int rc = fnmatch(lean_string_cstr(pattern), bytes, 0);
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
