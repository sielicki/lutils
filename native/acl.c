// SPDX-License-Identifier: Apache-2.0
#include "posix.h"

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
