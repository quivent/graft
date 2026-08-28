/* graftd — the hot path only: resolve a path through the manifests and execve
 * the leaf. No allocator, no stdio, no runtime init beyond crt0.
 *
 * Everything that mutates the namespace (:add, pack compilation, hashing) stays
 * in the Rust binary, which this execs for any `:` verb. Cold path, doesn't care.
 *
 * Manifest records are tab-separated:  kind \t name \t hash \t size \t desc */

#include <stdio.h>
#include <unistd.h>
#include <dlfcn.h>
#include <sys/wait.h>
#include <fcntl.h>
#include <string.h>
#include <stdlib.h>

#define BUF 262144
static const char chr_slash = '/';
static char home[1024];
static char path[1200];
static char mbuf[BUF];

static void die(const char *a, const char *b) {
    write(2, "graft: ", 7);
    write(2, a, strlen(a));
    if (b) { write(2, b, strlen(b)); }
    write(2, "\n", 1);
    _exit(1);
}

/* objects/<first two hex>/<rest>; hash arrives as "b3:<64 hex>" */
static void object_path(const char *hash) {
    const char *hex = strncmp(hash, "b3:", 3) == 0 ? hash + 3 : hash;
    int n = snprintf(path, sizeof path, "%s/objects/%c%c/%s", home, hex[0], hex[1], hex + 2);
    if (n <= 0 || n >= (int)sizeof path) die("path too long", 0);
}

static long mlen;                      /* bytes in mbuf, for bounds checks */

static long slurp(const char *file) {
    int fd = open(file, O_RDONLY);
    if (fd < 0) return -1;
    long n = 0, r;
    while ((r = read(fd, mbuf + n, BUF - 1 - n)) > 0) n += r;
    close(fd);
    mbuf[n] = 0;
    return n;
}

/* ---- manifest v2 -------------------------------------------------------
   Binary. Digests are interned and stored raw, which removed 55.8% of the
   old text format: one digest was restated 140 times in a 169-record node.

     "GRFTMF2\0"  u16 nents  u16 ndigests  u32 desc  u32 origin
     digests[ndigests]                     32 raw bytes each
     entries[nents]                        16 bytes each:
         u8 kind, u8 flags, u16 target, u32 name, u32 desc, u32 extra
     blob                                  NUL-terminated strings

   `target` indexes the digest table; for a ref it is unused and `extra`
   holds the path. `extra` otherwise holds argv[0] when flags bit 0 is set. */

/* Commit objects are still line-oriented text; this reads field `n` of a line.
   Manifests are binary and do not use it. */
static int field(const char *line, int n, char *out, int cap) {
    const char *p = line;
    for (int i = 0; i < n; i++) { p = strchr(p, '\t'); if (!p) return 0; p++; }
    const char *e = p;
    while (*e && *e != '\t' && *e != '\n') e++;
    int len = (int)(e - p);
    if (len >= cap) return 0;
    memcpy(out, p, len); out[len] = 0;
    return 1;
}

/* ---- shared little-endian and hashing helpers --------------------------- */

#define IDX_SLOT 16
static char idx[4 << 20];

static unsigned rd32(const unsigned char *p) {
    return (unsigned)p[0] | ((unsigned)p[1] << 8)
         | ((unsigned)p[2] << 16) | ((unsigned)p[3] << 24);
}

static unsigned fnv1a(const char *s) {
    unsigned h = 2166136261u;
    while (*s) { h ^= (unsigned char)*s++; h *= 16777619u; }
    return h;
}

#define MF_HDR 20
#define MF_SLOT 16

static unsigned mf_u16(const unsigned char *p) { return p[0] | (p[1] << 8); }

/* Returns the graftd kind code: 1 leaf, 2 node, 3 ref, 4 obj, 0 absent.
   hash_out receives a store digest or, for a ref, an absolute path. */
static int find(const char *name, char *hash_out, char *arg0_out) {
    const unsigned char *b = (const unsigned char *)mbuf;
    if (mlen < MF_HDR || memcmp(b, "GRFTMF2\0", 8) != 0) return 0;

    unsigned nents = mf_u16(b + 8), ndig = mf_u16(b + 10);
    unsigned ent_at = MF_HDR + ndig * 32;
    unsigned blob_at = ent_at + nents * MF_SLOT;
    if ((long)blob_at > mlen) return 0;
    const char *blob = (const char *)b + blob_at;
    long bloblen = mlen - blob_at;

    for (unsigned i = 0; i < nents; i++) {
        const unsigned char *e = b + ent_at + i * MF_SLOT;
        unsigned noff = rd32(e + 4);
        if ((long)noff >= bloblen) continue;
        if (strcmp(blob + noff, name) != 0) continue;

        unsigned kind = e[0], flags = e[1];
        unsigned target = mf_u16(e + 2), extra = rd32(e + 12);
        arg0_out[0] = 0;

        if (kind == 3) {                       /* ref: extra is a path, and if
                                                  flags bit 1 is set, argv[0]
                                                  follows it in the blob */
            if ((long)extra >= bloblen) return 0;
            const char *p = blob + extra;
            snprintf(hash_out, 1024, "%s", p);
            if (flags & 2) {
                const char *a = p + strlen(p) + 1;
                if (a - blob < bloblen) snprintf(arg0_out, 256, "%s", a);
            }
            return 3;
        }
        unsigned d = MF_HDR + target * 32;
        if ((long)(d + 32) > mlen) return 0;
        char *p = hash_out;
        *p++ = 'b'; *p++ = '3'; *p++ = ':';
        for (int k = 0; k < 32; k++) { static const char H[] = "0123456789abcdef";
            *p++ = H[b[d + k] >> 4]; *p++ = H[b[d + k] & 15]; }
        *p = 0;
        if ((flags & 1) && (long)extra < bloblen) snprintf(arg0_out, 256, "%s", blob + extra);
        return kind == 0 ? 2 : (kind == 1 ? 1 : 4);
    }
    return 0;
}


/* ---- compiled flat index ------------------------------------------------
   The whole namespace as one open-addressed table keyed on the full command
   path, so a command resolves in one probe of one file rather than a walk
   that opens a file per level. Falls back to the walk if absent. */

static int try_index(int argc, char **argv, const char *home_) {
    char p[1200];
    snprintf(p, sizeof p, "%s/index", home_);
    int fd = open(p, O_RDONLY);
    if (fd < 0) return 0;
    long n = 0, r;
    while ((r = read(fd, idx + n, sizeof idx - n)) > 0) n += r;
    close(fd);
    if (n < 24 || memcmp(idx, "GRFTIDX1", 8) != 0) return 0;

    unsigned char *h = (unsigned char *)idx;
    unsigned nslots = rd32(h + 8);
    unsigned char *slots = h + 24;
    if (nslots == 0 || (nslots & (nslots - 1))) return 0;

    char key[1024]; int klen = 0, best = -1, best_at = 0;
    for (int i = 1; i < argc; i++) {
        if (argv[i][0] == '-') break;
        if (klen + (int)strlen(argv[i]) + 2 >= (int)sizeof key) break;
        if (klen) key[klen++] = ' ';
        strcpy(key + klen, argv[i]);
        klen += (int)strlen(argv[i]);
        unsigned hv = fnv1a(key), j = hv & (nslots - 1);
        for (unsigned probe = 0; probe < nslots; probe++) {
            unsigned char *s = slots + (size_t)j * IDX_SLOT;
            unsigned koff = rd32(s + 4);
            if (!koff) break;
            if (rd32(s) == hv && !strcmp(idx + koff, key)) { best = (int)j; best_at = i; break; }
            j = (j + 1) & (nslots - 1);
        }
    }
    if (best < 0) return 0;

    unsigned char *s = slots + (size_t)best * IDX_SLOT;
    const char *target = idx + rd32(s + 8);
    unsigned aw = rd32(s + 12);
    unsigned aoff = aw & 0x00ffffff;
    if ((aw >> 24) == 1)
        die("that command is a mappable object, not an executable.\n"
            "  run it under a resident host:  graft :run", 0);
    if (aoff) argv[best_at] = idx + aoff;
    execv(target, &argv[best_at]);
    return 0;
}

/* ---- resident host ------------------------------------------------------
   `graft :run` reads one command per line and dispatches each in this
   process. An obj is mapped once and thereafter reached by a jump to an
   address memoised in the slot it was found at; everything else forks and
   execs, because a standalone executable cannot be called into. */

typedef int (*cmdfn)(int, char **);

#define MAXSLOTS (1 << 16)
static cmdfn slotfn[MAXSLOTS];

static cmdfn map_obj(unsigned slot, const char *p) {
    if (slot < MAXSLOTS && slotfn[slot]) return slotfn[slot];
    void *h = dlopen(p, RTLD_NOW | RTLD_LOCAL);
    if (!h) return 0;
    cmdfn f = (cmdfn)dlsym(h, "cmd_main");
    if (!f) { dlclose(h); return 0; }
    if (slot < MAXSLOTS) slotfn[slot] = f;
    return f;
}

static int host_one(int argc, char **argv, const char *home_, int *was_jump) {
    static int loaded; static unsigned nslots; static unsigned char *slots;
    if (!loaded) {
        char p[1200];
        snprintf(p, sizeof p, "%s/index", home_);
        int fd = open(p, O_RDONLY);
        if (fd < 0) return -1;
        long n = 0, r;
        while ((r = read(fd, idx + n, sizeof idx - n)) > 0) n += r;
        close(fd);
        if (n < 24 || memcmp(idx, "GRFTIDX1", 8)) return -1;
        nslots = rd32((unsigned char *)idx + 8);
        slots = (unsigned char *)idx + 24;
        loaded = 1;
    }
    char key[1024]; int klen = 0, best = -1, best_at = 0;
    for (int i = 0; i < argc; i++) {
        if (argv[i][0] == '-') break;
        if (klen + (int)strlen(argv[i]) + 2 >= (int)sizeof key) break;
        if (klen) key[klen++] = ' ';
        strcpy(key + klen, argv[i]);
        klen += (int)strlen(argv[i]);
        unsigned hv = fnv1a(key), j = hv & (nslots - 1);
        for (unsigned probe = 0; probe < nslots; probe++) {
            unsigned char *s = slots + (size_t)j * IDX_SLOT;
            unsigned koff = rd32(s + 4);
            if (!koff) break;
            if (rd32(s) == hv && !strcmp(idx + koff, key)) { best = (int)j; best_at = i; break; }
            j = (j + 1) & (nslots - 1);
        }
    }
    if (best < 0) return -1;

    unsigned char *s = slots + (size_t)best * IDX_SLOT;
    const char *target = idx + rd32(s + 8);
    unsigned aw = rd32(s + 12), aoff = aw & 0x00ffffff, kind = aw >> 24;
    if (aoff) argv[best_at] = idx + aoff;

    if (kind == 1) {
        cmdfn f = map_obj((unsigned)best, target);
        if (f) { *was_jump = 1; return f(argc - best_at, &argv[best_at]); }
    }
    *was_jump = 0;
    pid_t pid = fork();
    if (!pid) { execv(target, &argv[best_at]); _exit(127); }
    int st; waitpid(pid, &st, 0);
    return WIFEXITED(st) ? WEXITSTATUS(st) : 1;
}

static int run_host(const char *home_) {
    char line[4096];
    long jumps = 0, execs = 0, bad = 0;
    while (fgets(line, sizeof line, stdin)) {
        char *a[64]; int n = 0;
        for (char *t = strtok(line, " \t\n"); t && n < 63; t = strtok(0, " \t\n")) a[n++] = t;
        if (!n) continue;
        a[n] = 0;
        int jumped = 0;
        int rc = host_one(n, a, home_, &jumped);
        if (rc < 0) bad++; else if (jumped) jumps++; else execs++;
    }
    fprintf(stderr, "  %ld jumped, %ld exec'd, %ld unresolved\n", jumps, execs, bad);
    return 0;
}

int main(int argc, char **argv) {
    const char *h = getenv("GRAFT_HOME");
    if (h) { snprintf(home, sizeof home, "%s", h); }
    else {
        const char *hd = getenv("HOME");
        if (!hd) die("HOME is unset", 0);
        snprintf(home, sizeof home, "%s/.graft", hd);
    }

    if (argc > 1 && !strcmp(argv[1], ":run")) return run_host(home);

    /* Anything the fast path does not own goes to the full implementation. */
    int plain = 1;
    for (int i = 1; i < argc; i++)
        if (argv[i][0] == ':' || strcmp(argv[i], "--help") == 0 || strcmp(argv[i], "-h") == 0) { plain = 0; break; }
    if (argc < 2 || !plain) {
        snprintf(path, sizeof path, "%s/graft-full", home);
        execv(path, argv);
        die("cannot exec the full implementation at ", path);
    }

    if (try_index(argc, argv, home)) return 1;   /* never returns on success */

    char hash[1024], arg0[256];
    snprintf(path, sizeof path, "%s/HEAD", home);
    if (slurp(path) < 0) die("no namespace yet; run `graft :init`", 0);
    for (char *p = mbuf; *p; p++) if (*p == '\n') { *p = 0; break; }
    snprintf(hash, sizeof hash, "%s", mbuf);

    object_path(hash);                       /* HEAD -> commit */
    if (slurp(path) < 0) die("unreadable commit ", hash);
    char *r = strstr(mbuf, "\nroot\t");
    if (!r) die("commit has no root", 0);
    if (!field(r + 1, 1, hash, sizeof hash)) die("bad root record", 0);

    for (int i = 1; i < argc; i++) {
        object_path(hash);                   /* load the node we are standing on */
        if (slurp(path) < 0) die("unreadable node ", hash);
        int kind = find(argv[i], hash, arg0);
        if (!kind) { write(2, "graft: no child `", 17);
                     write(2, argv[i], strlen(argv[i]));
                     write(2, "` here\n", 7); _exit(1); }
        if (kind == 4)                        /* mappable: nothing here to map into */
            die("that command is a mappable object, not an executable.\n"
                "  run it under a resident host:  graft :run", 0);
        if (kind == 1 || kind == 3) {         /* leaf or ref: hand over the process */
            /* a ref already holds the path; a leaf holds a store hash */
            if (hash[0] == chr_slash) snprintf(path, sizeof path, "%s", hash);
            else object_path(hash);
            /* a leaf is invoked as its source file was named, so multi-call
               binaries (git-var, busybox) still recognise themselves */
            if (arg0[0]) argv[i] = arg0;
            execv(path, &argv[i]);
            die("exec ", path);
        }
    }
    /* Ran out of path while standing on a node: rendering help is cold. */
    snprintf(path, sizeof path, "%s/graft-full", home);
    execv(path, argv);
    die("cannot exec the full implementation at ", path);
}
