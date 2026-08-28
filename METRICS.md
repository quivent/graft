# Metrics

Every measurement taken during this work, in one place, with its conditions and
its status. Platform throughout: macOS 15.7.5, Apple silicon, warm page cache
unless stated.

**Status:** `current` — holds. `superseded` — replaced by a later, better
measurement. `RETRACTED` — was reported and is wrong; do not quote.

**On duplicates.** Where a quantity was measured twice and the results differ,
both rows appear. Cross-batch comparison is unsafe here: run-to-run variation
on millisecond-scale arms reached ~0.3 ms, and one arm measured 2.52 ms in one
batch and 3.79 ms in another. Only rows gathered together may be compared.

---

## 1. Process and program loading

| metric | value | conditions | status |
|---|---|---|---|
| `fork` + `exit`, no image loaded | 0.63 ms | 300 runs | current |
| asm, no crt — **but dyld-linked** | 2.25 ms | 300 runs | current |
| C, empty `main` | 2.37 ms | 300 runs | current |
| Rust, empty `main` | 3.33 ms | 300 runs | current |
| static asm, no dyld | refused, `SIGKILL` | ad-hoc signed, no output at all | current |
| `/bin/true` as a floor | 0.66 ms | | **RETRACTED** — does not exist on macOS; timed a failed exec |

Loading a program costs ~1.7 ms over `fork`, and it is **dyld**, not the kernel.
The platform refuses static binaries, so on macOS it cannot be avoided. On Linux
a static binary runs and the same work would be ~0.05 ms.

## 2. graft dispatch

| metric | value | conditions | status |
|---|---|---|---|
| leaf alone, no dispatcher | 2.43 ms | 300 runs | current |
| `nullexec` → leaf, zero file I/O | 4.59 ms | isolates image-load cost | current |
| `graftd` → leaf (C) | 4.28 ms | 6 files read | current |
| `graft` → leaf (Rust) | 5.02 ms | Rust runtime costs ~0.7 ms | current |
| harness: table probe + jump | 84.74 ns | 2e6 iterations | current |
| harness: direct call, no lookup | 13.87 ns | the floor | current |
| harness: fork + exec, warm | 1,640,952 ns | same 256 commands | current |
| **in the tool: resident host, steady** | **102 ns** | 1e6 dispatches | current |
| in the tool: earlier run | 108.5 ns | 1e6 dispatches, different batch | superseded |
| mapping setup | 252 ms | 256 programs, warm inodes | current |
| mapping setup, earlier run | 407 ms | same, colder | superseded |
| break-even vs one-shot | 138 dispatches | at 252 ms setup | current |
| break-even, earlier | 223 dispatches | at 407 ms setup | superseded |
| ratio, resident vs one-shot | ~18,000× | | current |
| one-shot → `ref` | 2.15 ms | 786 siblings | current |
| one-shot → `leaf` | 4.53 ms | 166 siblings | current |
| help at 3 / 166 / 786 children | 3.20 / 3.36 / 3.74 ms | flat with breadth | current |
| `git help -a`, 169 commands | 12.27 ms | | current |

The difference between the two resident-host rows is inode warmth at setup, not
steady-state cost; the steady figures agree to 6%.

## 3. graft resolution I/O

| metric | value | conditions | status |
|---|---|---|---|
| `read()`, 6 separate files | 42.50 µs | in-process, 2e5 iterations | current |
| `mmap()`, 6 separate files | 55.72 µs | same | current |
| `read()`, 1 packed file | 6.25 µs | same | current |
| earlier `read()` / `mmap()` / packed | 45.60 / 60.91 / 7.34 µs | first run, before the control was built in-process | superseded |
| linear scan, 500 records, first/mid/last | 20.9 / 2,798.7 / 5,085.2 ns | 3e5 iterations | current |
| hash probe, same three | 5.6 / 4.6 / 4.5 ns | flat with position | current |
| compiled node vs text, 500 records | 14,224 vs 66,936 B | 28 vs 133 B/cmd | current |
| flat index, end to end | 2.47 vs 2.50 ms | with vs without | current |
| "the flat index makes no difference" | | | **RETRACTED** — the index was never used: blob-relative offsets, file-relative reader, silent fallback to the walk. The first measurement compared the walk with itself. |

**Resolution is 1.2% of a one-shot invocation.** That is the ceiling on every
optimisation inside the process model, and the compiled node demonstrates it:
1,125× at the component, no measurable end-to-end change.

## 4. graft manifests

| metric | value | conditions | status |
|---|---|---|---|
| v1 text, all four nodes | 115,503 B | 1,157 commands | superseded |
| **v2 binary, all four nodes** | **59,868 B** | 1.92× | current |
| v2 by node: git / sys / sbin | 9,305 / 38,914 / 11,649 B | 2.18× / 1.92× / 1.72× | current |
| v1 record, one entry | 101 B | vs git tree entry 35 B | superseded |
| v1 record field split | kind 4, name 3, digest 67, size 7, arg0 7, desc 7, seps 6 | digest = 66% | superseded |
| v1 node byte budget, 169 records | digest 55.8%, desc 11.1%, arg0 11.1%, name 7.7%, size 5.6%, seps 5.0%, kind 3.3% | 75% derivable or repeated | superseded |
| 500-command node, v1 | 66,961 B | 133 B/cmd | superseded |
| flat index | 116,113 B | 65,536 table + 50,553 string blob | current |
| index vs manifests | 116,113 vs 59,868 B | **the index is larger than what it indexes** | current, unfixed |
| field entropy | 888 bits carrying 17.9 | a 50× encoding | current |
| `sys` node: fixed slots vs blob | 12,576 vs 26,318 B | 68% is strings | current |
| `sys` derivable ref paths | 13,869 B, 36% of the node | 748 of 786 are `/usr/bin/` + name | current, unfixed |
| interner storing duplicates | 6,241 B in one node | 0 of 786 descs shared with their name | fixed |

## 5. graft corpus

| metric | value | conditions | status |
|---|---|---|---|
| commands mapped | 1,157 | git + `/usr/bin` + `/usr/sbin`, built in 2.8 s | current |
| objects stored | 35 | | current |
| git's 169 commands | 27 distinct binaries | **git and graft independently agree** | current |
| store, copied in, universal binaries | 42.9 MB | where it started | current |
| store, thinned to arm64 | 21.2 MB | 2.01×, before any compression | current |
| store, thinned + per-object zstd -19 | 8.5 MB | random access preserved | current |
| **git packfile, same thinned input** | **5.2 MB** | **git wins 1.61×** | current |
| git packfile, fat universal input | 11.1 MB | what git was handed originally | current |
| store, all-refs | 63 KB, 11 objects | points at what is already present | current |
| "graft beats git 1.3×" | | | **RETRACTED** — artefact of handing git both architectures |
| "graft beats git 178×" | | | **RETRACTED** — category error; `PATH` names the same commands in ~200 B |

## 6. Command-count scaling

One Go binary constructing one command object per subcommand at startup, which
is what cobra, clap, click and argparse each do. Only the count varies.

| subcommands | cost | status |
|---|---|---|
| 10 | 3.02 ms | current |
| 100 | 3.55 ms | current |
| 500 | 3.16 ms | current |
| 2,000 | 3.77 ms | current |
| graft, 4 commands, same batch | 3.79 ms | current |
| graft, 500 commands, same batch | 3.59 ms | current |

Not monotonic. **Breadth is nearly free for the incumbent design too**, so flat
scaling is parity, not advantage.

## 7. Platform limits

| metric | value | conditions | status |
|---|---|---|---|
| first exec of a never-run inode | 94–148 ms | flat across 49 KB → 4.2 MB | current |
| second exec | 1.65–2.13 ms | 48–76× | current |
| by size: 49 KB / 545 KB / 4.2 MB | 115.43 / 125.23 / 119.96 ms | flat ⇒ not signature hashing | current |
| warming: `codesign -v` | no effect | 99.38 ms after | current |
| warming: strip provenance xattr | no effect | 122.50 ms after | current |
| warming: clear xattrs + re-sign | no effect | 128.95 ms after | current |
| warming: execute once | works | 1.66 ms after, but runs untrusted code | current |
| relocated platform binary | `SIGKILL`, no output | `Platform identifier` in signature | current |
| relocated ordinary binary | runs, exit 0 | Xcode `git-add` | current |
| corpus commands that cannot relocate | 991 of 1,157 | | current |
| block padding, 306 loose objects | **75%** | 316,232 B logical in 1,277,952 B | current |
| block padding, after `git gc` | 8% | 9 files | current |
| block padding, graft all-refs | 36% | 65,111 B in 102,400 B | current, unfixed |
| block padding, graft corpus | 0% | 35 objects averaging 1.3 MB | current |

## 8. Compression

| metric | value | conditions | status |
|---|---|---|---|
| 27 binaries, per-file gzip -9 | 20.3 MB | 2.11× | current |
| 27 binaries, per-object zstd -19 | 16.3 MB | 2.63×, random access kept | current |
| 27 binaries, tar + gzip -9 | 20.2 MB | solid, no better than per-file | current |
| 27 binaries, tar + zstd -19 --long=27 | 5.7 MB | **no random access** | current |
| 27 binaries, tar + xz -9e | 5.2 MB | no random access | current |
| fixed-block dedup, 4 / 16 / 64 KB | 1.5% / 0.3% / 0.0% | shared code sits at unaligned offsets | current |
| graft manifest, gzip -9 | 20,290 → 3,440 B | 5.9× | current |
| structure alone / compression alone / both | 2.62× / 5.90× / 6.49× | **they do not stack** | current |
| "graft cannot compress" | | | **RETRACTED** — cannot compress *and execute in place*; inflate-before-use is available |

gzip's 32 KB window cannot see redundancy at megabyte distances, which is why
solid gzip is no better than per-file and long-window zstd is 3.5× better.

## 9. Digests

| encoding | BLAKE3-256 | SHA-1 |
|---|---|---|
| raw | 32 B | 20 B |
| hex | 64 B | 40 B |
| base32 RFC4648 | 52 B | 32 B |
| base64url | 43 B | 27 B |
| z85 | 40 B | 25 B |
| base58 | 44 B | 27 B |

| metric | value | status |
|---|---|---|
| gzip -9 on 303 raw digests | 0.994× — **larger** | current |
| zstd -19 | 0.998× — larger | current |
| xz -9e | 0.989× — larger | current |
| bzip2 -9 | 0.927× — larger | current |
| sorted, shared leading bytes | 0.38 per digest | current |
| interning, 27 distinct in 169 records | 11.0× | current |

**Digests do not compress.** A cryptographic hash is maximally entropic by
construction. They can only be avoided — by interning where they repeat, or by
truncating — never squeezed.

## 10. Collision probability under truncation

| n objects | 8 B: index holds any pair, n²/2⁶⁵ | 8 B: a lookup hits a false positive, n/2⁶⁴ | 20 B: any pair |
|---|---|---|---|
| 10² | 2.7e-16 | 5.4e-18 | 3.4e-45 |
| 10⁶ | 2.7e-08 | 5.4e-14 | 3.4e-37 |
| 10⁹ | 2.7e-02 | 5.4e-11 | 3.4e-31 |
| 10¹² | 2.7e+04 | 5.4e-08 | 3.4e-25 |

Truncation costs **no safety**: a hit is confirmed by rehashing against all 160
bits, and a prefix index has no false negatives, so absence is exact and free.
The first column is the wrong metric to quote — it says a colliding pair exists
somewhere, not that a lookup will ever touch one.

## 11. git's own formats, measured

| metric | value | status |
|---|---|---|
| digest in a tree object | 20 raw bytes | current |
| digest in the index | 20 raw bytes | current |
| **digest in a commit object** | **40 ASCII hex characters** | current |
| a commit's tree + parent | 80 B where 40 would do | current |
| tree entry | 41 B/entry, 6,975 B for 169 | current |
| commit object | 123 B | current |
| index, 300 entries | 24,032 B | current |
| index fields with ONE distinct value | 9 of 11 | current |
| — genuinely invariant: `dev`, `uid`, `gid`, `mode` | 4,800 B | current |
| — constant only in that test data: `ctime`, `mtime`, `size` | 6,000 B | current |
| index 8-byte alignment padding | 1,908 B | current |
| `.idx` per object | 31.5 B | current |
| — fanout / digest / CRC / offset | 1,024 B + 20 + 4 + 4 per object | current |

The index's stat fields looked like 45% waste and are not: they are what lets
`status` decide "unchanged" from a `stat`, without reading or hashing the file.

## 12. bit

| metric | bit | git | status |
|---|---|---|---|
| `hash-object` | **1.6 ms** | 8.3 ms | current |
| `write-tree` | **6.7 ms** | 8.7 ms | current |
| `add`, 450 files, via `popen("find")` | 20.1 ms | | superseded |
| `add`, 450 files, explicit list | 12.5 ms | | superseded |
| **`add`, 450 files, via `readdir`** | **12.2 ms** | 10.7–16.7 ms | current |
| the subprocess cost | 7.6 ms of 20.1 | 38% | current |
| `cat-file -e`, miss | **13.86 µs** | | current |
| `cat-file -e`, hit | 39.40 µs | | current |
| the confirming inflate | 25.54 µs | 2.8× | current |
| pack index | **12.0 B/object** | 31.5 B/object | current |
| pack, 203 objects | 154,465 B pack + 2,448 B idx | | current |
| disk, packed vs loose | **4.7×** | 3.6× via `git gc` | current |
| pack → delete loose → unpack | every object id identical | lossless | current |
| `git fsck`, packed / unpacked | exit 2 / exit 0 | reversible | current |
| parity assertions | 10/10 | including `git fsck` 0 | current |
| code | ~1,000 lines C, 11 commands | | current |

## 13. Code size

| | lines | |
|---|---|---|
| graft, mutation path (Rust) | 1,213 | compiler, hashing, commits, help |
| graft, resolution path (C) | 342 | resolve, both hosts |
| bit, library + commands (C) | ~1,000 | 11 commands |
| specs and research (Markdown) | ~1,700 | |
