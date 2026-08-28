# graft & bit

Two related systems, built together.

**bit** is git's data model reimplemented in ~2,000 lines of C. It writes
byte-identical objects, so a repository bit creates is one git reads — verified
by `git fsck` and by comparing every object digest. It implements 20 of git's 23
common commands and is faster than git on all 26 operations measured.

**graft** is a command-line namespace: a command tree stored as a merkle DAG of
content-addressed records, outside any program. bit is grafted into it, which is
how the two connect — but bit does not depend on graft and runs standalone.

---

## Table of contents

- [bit](#bit)
  - [Compatibility](#compatibility)
  - [Commands](#commands)
  - [Usage](#usage)
  - [Benchmarks](#benchmarks)
  - [Optimisations](#optimisations)
  - [Trade-offs](#trade-offs)
  - [Caveats](#caveats)
- [graft](#graft)
- [Reproducing every measurement](#reproducing-every-measurement)
- [Repository layout](#repository-layout)
- [Documents](#documents)

---

# bit

## Compatibility

bit and git write the same bytes. This is the specification, not an aspiration,
and it is asserted by `bit/test/parity.sh` in ten places:

| assertion | how |
|---|---|
| blob digests match | four `hash-object` comparisons: small, large, nested, executable |
| tree digests match | `write-tree` over nested directories with mixed 100644/100755 modes |
| git reads bit's index | `git status --short` after `bit add` |
| git reads bit's commits | `git log` after `bit commit` |
| the repository is valid | `git fsck` exits 0 |
| bit reads its own objects | `cat-file -t` on a bit-written commit |
| the histories agree | `bit log --oneline` equals `git log --oneline` |

Object formats are git's exactly: `zlib("<type> <len>\0" + content)` at
`.git/objects/ab/cdef…`, named by SHA-1; trees as `"<mode> <name>\0"` plus 20
raw digest bytes; commits as text with 40-character hex digests; and the index
in git's binary v2 format, which is why `git status` can read a staging area
that `bit add` wrote.

Two formats are **bit's own** and git cannot read them: `.git/bitpack/` (see
[Trade-offs](#trade-offs)) and `refs/remotes/origin/*` written by `bit fetch`.
Neither is required — `bit unpack` restores full git readability.

## Commands

20 of git's 23 common commands, plus 6 plumbing commands.

| | |
|---|---|
| **repository** | `init` `clone` |
| **working tree** | `add` `status` `diff` `restore` `checkout` `rm` `mv` `reset` |
| **history** | `commit` `log` `show` `tag` |
| **branching** | `branch` `switch` `merge` `rebase` |
| **transport** | `fetch` `push` `pull` |
| **plumbing** | `hash-object` `cat-file` `write-tree` `pack` `unpack` |

Not implemented: `grep`, `bisect`, `backfill`. Each duplicates something that
exists elsewhere — `grep` is a system tool, `bisect` is a driver loop over
`checkout`, and `backfill` only has meaning for partial clones.

## Usage

```sh
cd bit && ./build.sh          # builds each command twice: a .dylib and a binary
export PATH="$PWD/build/bin:$PATH"

init .                        # commands are individual binaries, so `init`, not `bit init`
add .
commit -m "first"
status
diff
log --oneline
```

Each command is a standalone executable *and* a shared object exporting
`cmd_main`, so the same source runs either as a process or mapped into a host.
Under graft the namespace supplies the `bit` prefix:

```sh
graft :add ./bit --at bit
printf 'bit init .\nbit add .\nbit commit -m x\n' | graft :run
```

## Benchmarks

macOS 15.7.5, Apple silicon, 450 files. Trees asserted identical before any
timing is reported. Full method and the complete table in
[bit/BENCHMARK.md](bit/BENCHMARK.md).

| operation | bit | git | |
|---|---|---|---|
| `init` | 2.24 ms | 12.64 ms | 5.64× |
| `hash-object -w` | 1.70 ms | 10.26 ms | 6.02× |
| `add`, 450 files | 3.10 ms | 11.81 ms | 3.81× |
| `write-tree` | 6.08 ms | 10.49 ms | 1.73× |
| `status` | 3.64 ms | 11.85 ms | 3.26× |
| `commit` | 8.20 ms | 16.90 ms | 2.06× |
| `log --oneline` | 2.57 ms | 11.58 ms | 4.51× |
| `checkout` | 3.40 ms | 13.42 ms | 3.95× |
| `diff` | 3.20 ms | 11.64 ms | 3.64× |
| `show` | 2.32 ms | 11.15 ms | 4.80× |
| `cat-file -e`, miss | 1.79 ms | 18.76 ms | 10.46× |
| `clone`, 100 files | 9.03 ms | 10.66 ms | 1.18× |
| `fetch`, nothing new | 1.86 ms | 26.16 ms | 14.10× |
| `push`, nothing new | 2.22 ms | 17.16 ms | 7.72× |

| packing | bit | git |
|---|---|---|
| index | **12.0 B/object** | 32.5 B/object |
| disk vs loose | 4.7× | 3.6× |

**How to read these.** The 5–6× on small operations is largely git's startup:
git loads a 4 MB binary that parses configuration and discovers a repository
before doing anything. The honest rows are the ones where bit's own algorithms
carry the result — `write-tree` 1.73×, `reset` 1.87×, `commit` 2.06×, `clone`
1.18× — and those margins are much narrower. git also does more in several arms:
it honours `.gitignore`, supports worktrees, submodules, hooks and pathspec
magic, none of which bit implements.

## Optimisations

Every one came from measurement, and four of the five were defects in bit
rather than clever ideas.

| change | effect |
|---|---|
| `readdir` instead of `popen("find")` per directory | `add` 20.1 → 12.2 ms |
| consult the index stat cache; skip unchanged files | `add` 12.2 → 7.6 ms |
| binary search the sorted index instead of scanning | `add` 7.6 → 4.1 ms |
| `index_upsert` stops calling `qsort` on every insert | `add` 4.1 → 3.1 ms |
| decide the skip **before** inflating the object | `checkout` 15.0 → 2.8 ms |

`add`: **20.1 → 3.1 ms.** `checkout`: **34.5 → 2.8 ms.**

The last row is the instructive one. `object_read` was being called before the
test that decides whether to write, so every blob was decompressed and then
discarded. Deciding from `stat` costs a syscall; deciding from content costs a
read, an inflate and a SHA-1.

### The pack index

git's `.idx` spends 31.5 B/object. bit spends 12.0.

| part | git | bit | why |
|---|---|---|---|
| fanout table | 1,024 B | 0 | 300 sorted entries is eight probes |
| digest | 20 B/obj | 8 B/obj | a prefix is a filter, not an identifier |
| CRC32 | 4 B/obj | 0 | the digest already proves the content |
| offset | 4 B/obj | 4 B/obj | unchanged |

Truncating the digest costs **no safety**. A hit is confirmed by rehashing the
candidate against all 160 bits, and a prefix index has no false negatives — so
absence is exact and free, and only presence pays a decompression. Measured
in-process: miss 13.86 µs, hit 39.40 µs.

### Transport

Content addressing does the work git needs a protocol for. "What do you need?"
is answered by `access()` on a path, so the negotiation is visible in the
output:

```
clone   5 objects reachable, 5 transferred, 0 already present
push    8 reachable, 3 new, 5 already present
fetch   11 reachable, 3 new
pull    11 reachable, 0 new
```

## Trade-offs

| gain | cost |
|---|---|
| `bit pack`: 12.0 B/object index, 4.7× less disk | **git cannot read the objects while packed.** Reversible: `bit unpack` restores loose form, losslessly — verified, every object id identical |
| 8-byte digest prefix in the index | a *positive* existence check pays one decompression; git answers from the index alone |
| no CRC32 | objects cannot be copied between packs without inflating |
| no fanout table | eight binary-search probes rather than ~4 bucketed |
| stat cache for `status`/`add`/`checkout` | requires the racy-index guard, or it is *wrong* (see Caveats) |
| `push` is fast-forward only | cannot force-push; refuses rather than discarding remote commits |
| `pull` fast-forwards or stops | does not start a merge the caller did not ask for |

## Caveats

- **Single platform.** macOS 15.7.5, Apple silicon. Nothing is tested elsewhere.
  `.dylib` output and `lipo` assumptions are Darwin-specific.
- **No delta encoding.** git's pack stores similar objects as instructions to
  reconstruct one from another. bit compresses each independently. Worth nothing
  on the random blobs benchmarked here; worth a great deal on real source.
- **File-granularity merge.** A file changed on both sides is reported as a
  conflict, not merged line by line. `merge` and `rebase` both stop rather than
  guess.
- **Lightweight tags only.** An annotated tag is a fourth object type bit lacks.
- **No `.gitignore`, worktrees, submodules, hooks, or pathspec magic.**
- **Transport is local-path only.** No SSH or HTTP. The negotiation is real; the
  wire is a filesystem.
- **`merge_base` caps at 4,096 commits** of ancestry per side.
- **Benchmark variance.** Run-to-run variation reaches ~0.3 ms on
  millisecond-scale arms. Only rows gathered in one batch may be compared;
  `test/vs-git.sh` gathers all of them together for this reason.

---

# graft

A command namespace stored as data rather than as code. Interior nodes are
*manifests* — records listing children by digest, with each child's description
captured at install time — so enumeration requires no child process, and
dispatch performs exactly one `execve`, at the leaf.

| | |
|---|---|
| resident-host dispatch | **102 ns** |
| one-shot dispatch | ~1.8 ms |
| ratio | ~18,000×, break-even 138 dispatches |
| help at 3 / 166 / 786 children | 3.20 / 3.36 / 3.74 ms |
| corpus | 1,157 commands from git + `/usr/bin` + `/usr/sbin` |

The central measurement: **resolution is 1.2% of a one-shot invocation**, which
bounds every optimisation inside the process model. A compiled index measured
1,125× faster at the component it replaces and produced no end-to-end change.
The available factor is in not loading a program at all.

See [ARCHITECTURE.md](ARCHITECTURE.md) for how to build a system like this,
[METRICS.md](METRICS.md) for every measurement, and
[research/](research/) for the analysis, including
[what turned out to be wrong](research/01-corrections.md).

---

# Reproducing every measurement

```sh
# bit: correctness, then the head-to-head
cd bit
./build.sh
./test/parity.sh          # 10 assertions against real git; exits non-zero on any failure
./test/vs-git.sh          # 26 paired operations, one batch, trees asserted identical
N=2000 ./test/vs-git.sh    # a different tree size

# graft
cargo build --release
(cd fast && cc -O2 -Wall -Wextra -o graftd graftd.c)
./corpus/build.sh          # maps git + /usr/bin + /usr/sbin, ~2.8 s
./bench/run.sh             # process floor, resolution I/O, node lookup, dispatch
```

Every harness applies the same discipline, each rule of which was learned by
getting it wrong:

- **Probe before timing.** A child that fails to `exec` is reported, never
  timed. A nonexistent path otherwise yields a fast, stable, meaningless number.
- **Distinguish signals from exit codes.** `$? >> 8` is 0 for a signalled
  process; a `SIGKILL` looks like success unless `$? & 127` is checked.
- **Redirect stdin.** A command reading to EOF otherwise inherits the terminal
  and hangs.
- **Warm inodes.** The first execution of a never-run inode costs ~95 ms here.
- **One batch.** Cross-batch comparison is invalid at this scale.
- **Assert correctness alongside speed.** `vs-git.sh` compares `write-tree`
  output from both before trusting any row.

---

# Repository layout

| | |
|---|---|
| `bit/lib/` `bit/cmd/` | the implementation: one file per command, each exporting `cmd_main` |
| `bit/test/` | `parity.sh`, `vs-git.sh`, `bench.sh` |
| `bit/spec/` | the pack format and the reasoning behind it |
| `src/` `fast/` | graft: Rust mutation path, C resolution path |
| `spec/` | graft wire formats, dispatch rules, platform constraints |
| `research/` | measurements, corrections, the architecture paper, the git comparison |
| `papers/` | three typeset papers (`typst compile *.typ`) |
| `corpus/` `bench/` | namespace construction and measurement harnesses |

# Documents

| | |
|---|---|
| [METRICS.md](METRICS.md) | every measurement, with conditions and status |
| [ARCHITECTURE.md](ARCHITECTURE.md) | how to build a system like graft |
| [bit/BENCHMARK.md](bit/BENCHMARK.md) | the full head-to-head and its method |
| [bit/spec/01-pack.md](bit/spec/01-pack.md) | the pack format |
| [research/01-corrections.md](research/01-corrections.md) | claims that were reported and were wrong |
| [research/03-versus-git.md](research/03-versus-git.md) | graft against git, and where that comparison fails |

## Status of claims

`METRICS.md` marks every measurement `current`, `superseded`, or `RETRACTED`.
Six are retracted, kept in place with the reason. Notably: a storage comparison
that reversed under equal inputs, a 178× figure that was a category error, and a
"the index makes no difference" result measured on a code path that silently
never ran.
