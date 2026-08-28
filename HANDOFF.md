# Handoff

State of the work, what is proven, what is broken, and what to do next.
Written for someone picking this up cold.

---

## What this is

A command-line system whose command tree is stored outside any program, as a
merkle DAG of content-addressed objects. Interior nodes are data records, not
executables. A path resolves to an addressable object; whether that object is
`execve`d as a fresh process or jumped to in an already-running host is a
property of the host, not of the tree.

Two things came out of it worth keeping:

1. **Dispatch cost is program loading, not routing.** Routing is ~1.2% of a
   one-shot invocation. Removing the process — mapping commands into a resident
   host and jumping — is 16,817x.
2. **git's object model transfers to a command namespace.** `bit/` is git's
   plumbing rebuilt on this machinery, and it writes repositories real git
   reads: `git fsck` returns 0, `git log` reads its commits.

---

## Current state

### Works, verified

| | |
|---|---|
| object store, commits, rollback, determinism | yes |
| pack compiler, four record kinds (`node`/`leaf`/`obj`/`ref`) | yes |
| one-shot host (`execve`), resident host (`graft :run`) | yes |
| flat index, whole-namespace, one probe per command | yes |
| manifest v2, binary, interned raw digests | **yes, just landed** |
| corpus: 1,157 commands from git + `/usr/bin` + `/usr/sbin` | builds in 2.8 s |
| `bit`: 7 commands, byte-parity with git | yes |

Installed: `~/.local/bin/graft` (C resolution path), `~/.graft/graft-full`
(Rust mutation path), namespace at `~/.graft`.

### Broken or missing

- **`spec/02-manifest.md` documents the v1 text format.** The code is v2 binary.
  The spec and the implementation disagree. Fix this first; it will mislead.
- **No lazy fetch.** Manifests carry a digest but no source, so a namespace
  copied without its objects cannot heal itself. This is the single most
  important missing piece — see below.
- **No verification.** Objects are executed from their path without re-hashing.
  git has `fsck`; this has nothing.
- **No GC, no removal.** A failed `:add` leaks whatever it had already stored.
- **No branches.** Single-parent commits, `HEAD` only.
- **Cold start unresolved.** ~95 ms on the first execution of every newly
  stored object, and no safe way to pay it in advance was found.

---

## The numbers, and what they mean

Measured on macOS 15.7.5, Apple silicon, warm unless stated.

| | |
|---|---|
| fork + exit, no image loaded | 0.63 ms |
| C empty `main` | 2.37 ms |
| resolution: HEAD, commit, four manifests | 42.5 µs |
| **one-shot dispatch** | **~1.83 ms** |
| **resident host, steady state** | **108.5 ns** |
| ratio | 16,817x, break-even 223 dispatches |

The number that governs everything: **routing is 1.2% of a one-shot
invocation.** Every optimisation inside the process model is bounded by it. The
flat index is 1,125x faster at the component it replaces and produces no
measurable end-to-end change. Do not spend effort there expecting latency.

Storage, 1,157 commands:

| | |
|---|---|
| manifests, v1 text | 115,503 B |
| manifests, v2 binary | 59,868 B (1.92x) |
| routing table at the layout in `spec/10` | ~9 KB projected |
| object store (166 stored, 991 referenced) | 43 MB |

---

## What I got wrong, so you do not repeat it

**The framing error.** I treated one-process-per-invocation as fixed and spent
most of the work optimising the 1.2% around it — assembly, mmap, packed
indexes, hash tables. All correct, all irrelevant. `exec` is the cost.

**Three silent fallbacks reported as results.** A fast path failed, fell back to
the slow path without saying so, and I measured the slow path against itself.
The worst: the flat index encoded string offsets relative to its blob while the
reader computed them relative to the file, so every lookup missed. **If you
build a fast path with a fallback, count the fallbacks and print the count.**

**Timing things that never ran.** `/bin/true` does not exist on macOS; timing it
measures a failed exec, which is fast and stable and meaningless. The harness in
`bench/lib.pl` now probes each command once and refuses to time anything that
fails to exec. Keep that.

**Claiming a choice was a constraint.** I wrote that graft "cannot compress"
because objects must be executable. It cannot compress them *and execute them in
place*, which is not the same thing — inflating before use is available and
takes 42.9 MB to 16.3 MB with random access preserved.

**Not showing the data.** I was asked repeatedly for byte-level slices of the
manifest and kept answering with summary statistics. The moment the actual bytes
were laid out, three redundancies were obvious in seconds that I had not found
in hours. Dump the bytes.

---

## What to do next, in order

### 1. Lazy fetch

The most important missing piece, and the one that makes the rest cohere. Ship
the ~60 KB namespace; fetch a leaf the first time it is invoked. Add a source to
the record — the format has room. git's fetch protocol has already solved the
negotiation and its shape should be borrowed rather than reinvented.

Why it matters more than it looks: the 43 MB store exists only because objects
were eagerly copied in. With lazy fetch the store is the working set, and for
git specifically 140 of 169 commands are the same binary, so exercising ten
commands materialises about three objects.

### 2. Finish the record

v2 landed at 1.92x. Remaining, measured in `spec/08` and `spec/09`:

- `argv[0]` is stored for all 169 git records because it is `git-add` against a
  name of `add`. A per-node common prefix would remove it entirely.
- `desc` is generated as `"git " . name` for every corpus record: 11% of the
  file carrying nothing. Either require it to be authored or drop it.
- Digests are 32 raw bytes addressing 2^256 for a store of 808 objects.
  Truncation composes with interning; see `spec/09` §5 for the collision maths.

### 3. The routing table

`spec/10` lays out four layouts with costs. A minimal perfect hash is both the
smallest and the only one with zero intra-set collisions, which is available
because the key set is known at compile time. Projected ~9 KB for the whole
corpus, which is the cache-residency property the architecture exists for.

### 4. Verification

An `fsck` equivalent. Cheap, absent, and the honest gap against git.

---

## Layout

| | |
|---|---|
| `ARCHITECTURE.md` | how to build a system like this: components, order, failure modes |
| `spec/` | wire formats, dispatch rule, platform constraints, entropy analysis |
| `research/` | measurements, the corrections log, the paper, the git comparison |
| `papers/` | three typeset papers, `typst compile *.typ` |
| `corpus/` | `build.sh` maps git + `/usr/bin` + `/usr/sbin` |
| `bench/` | `run.sh` reproduces the tables |
| `src/` | Rust: compiler, hashing, commits, help |
| `fast/` | C: resolution and both hosts |
| `bit/` | git's plumbing rebuilt on this machinery |

## Build and verify

```sh
cargo build --release
(cd fast && cc -O2 -Wall -Wextra -o graftd graftd.c)
./corpus/build.sh
./bench/run.sh

cd bit && ./build.sh
# parity: bit writes a repository git reads
mkdir /tmp/t && cd /tmp/t && ~/src/graft/bit/build/bin/init .
echo hi > a && ~/src/graft/bit/build/bin/add a
~/src/graft/bit/build/bin/commit -m first
git log --oneline && git fsck
```

Checks that should hold: re-adding an unchanged pack produces an unchanged root
and no commit; changing one leaf changes that record, its parent and the root
and nothing else; help at a node with 786 children costs about what it costs at
a node with three; a command that reads stdin still reads stdin through the
resolver; exit codes propagate.
