// Optional PCRE2 8-bit backend for grep -P. Neither the development
// headers nor a PCRE2 link dependency are required by the build.
#include <lean/lean.h>
#include <dlfcn.h>
#include <stdint.h>
#include <stdlib.h>

typedef lean_obj_res Result;
typedef b_lean_obj_arg Arg;

// Public PCRE2 10.x ABI constants and opaque types.
enum { PCRE2_CASELESS = 8, PCRE2_NOTEMPTY = 4, PCRE2_ERROR_NOMATCH = -1 };
typedef struct pcre2_real_code_8 Code;
typedef struct pcre2_real_match_data_8 Matches;
typedef struct pcre2_real_compile_context_8 CompileContext;
typedef struct pcre2_real_match_context_8 MatchContext;
typedef struct pcre2_real_general_context_8 GeneralContext;

typedef struct {
    void *lib;
    Code *code;
    Matches *data;
    int (*match)(const Code *, const uint8_t *, size_t, size_t, uint32_t, Matches *, MatchContext *);
    size_t *(*offsets)(Matches *);
    int (*message)(int, uint8_t *, size_t);
    void (*free_code)(Code *);
    void (*free_data)(Matches *);
} Regex;

static Result failure(const char *message) {
    return lean_io_result_mk_error(lean_mk_io_user_error(lean_mk_string(message)));
}

static Result pcre_error(Regex *re, int err) {
    uint8_t message[256];
    if (re->message(err, message, sizeof message) < 0) return failure("PCRE2 error");
    return failure((const char *)message);
}

static void release(void *obj) {
    Regex *re = obj;
    if (re->data) re->free_data(re->data);
    if (re->code) re->free_code(re->code);
    if (re->lib) dlclose(re->lib);
    free(re);
}

static void visit(void *obj, Arg fn) {} // No Lean references.
static lean_external_class regex_class = {release, visit};

Result grep_pcre_compile(Arg pattern, uint8_t insensitive) {
    Regex *re = calloc(1, sizeof *re);
    if (!re) return failure("out of memory");
    re->lib = dlopen("libpcre2-8.so.0", RTLD_NOW | RTLD_LOCAL);
    if (!re->lib) {
        release(re);
        return failure("-P requires libpcre2-8.so.0");
    }
    Code *(*compile)(const uint8_t *, size_t, uint32_t, int *, size_t *, CompileContext *) =
        dlsym(re->lib, "pcre2_compile_8");
    Matches *(*create)(const Code *, GeneralContext *) =
        dlsym(re->lib, "pcre2_match_data_create_from_pattern_8");
    re->match = dlsym(re->lib, "pcre2_match_8");
    re->message = dlsym(re->lib, "pcre2_get_error_message_8");
    re->offsets = dlsym(re->lib, "pcre2_get_ovector_pointer_8");
    re->free_data = dlsym(re->lib, "pcre2_match_data_free_8");
    re->free_code = dlsym(re->lib, "pcre2_code_free_8");
    if (!compile || !create || !re->match || !re->message ||
        !re->offsets || !re->free_data || !re->free_code) {
        release(re);
        return failure("missing PCRE2 8-bit API");
    }
    int err;
    size_t offset;
    re->code = compile(lean_sarray_cptr(pattern), lean_sarray_size(pattern),
                       insensitive ? PCRE2_CASELESS : 0, &err, &offset, NULL);
    if (!re->code) {
        Result error = pcre_error(re, err);
        release(re);
        return error;
    }
    re->data = create(re->code, NULL);
    if (!re->data) {
        release(re);
        return failure("cannot allocate PCRE2 match data");
    }
    return lean_io_result_mk_ok(lean_alloc_external(&regex_class, re));
}

// The synchronous record reader reuses one match buffer per compiled pattern.
Result grep_pcre_find(Arg regex, Arg line, size_t start, uint8_t nonempty) {
    Regex *re = lean_get_external_data(regex);
    size_t len = lean_sarray_size(line);
    if (start > len) return failure("invalid PCRE2 search offset");
    int rc = re->match(re->code, lean_sarray_cptr(line), len, start,
                       nonempty ? PCRE2_NOTEMPTY : 0, re->data, NULL);
    if (rc == PCRE2_ERROR_NOMATCH) return lean_io_result_mk_ok(lean_mk_empty_array());
    if (rc < 0) return pcre_error(re, rc);
    size_t *offsets = re->offsets(re->data);
    if (offsets[0] > offsets[1] || offsets[1] > len || (nonempty && offsets[1] <= start))
        return failure("invalid PCRE2 match range");
    lean_object *bounds = lean_alloc_array(2, 2);
    lean_array_set_core(bounds, 0, lean_usize_to_nat(offsets[0]));
    lean_array_set_core(bounds, 1, lean_usize_to_nat(offsets[1]));
    return lean_io_result_mk_ok(bounds);
}
