# Architecture

How to build a command-line system whose command tree is data and whose
commands are binaries. This document is for someone implementing the
architecture, not for someone using an implementation of it. For the latter see
[spec/07-building-commands.md](spec/07-building-commands.md).

It is organised as: what the components are and what each is responsible for;
the order to build them in and why that order; the decisions that are
load-bearing, with their consequences; and the failure modes to design against,
all of which are ones this implementation hit.

---

## 1. The shape

Seven components. The arrows are "depends on", so they are also the build order.

```
        ┌──────────────┐
        │  object store│  content-addressed blobs, atomic write
        └──────┬───────┘
               │
      ┌────────┴────────┐
      │                 │
┌─────▼─────┐    ┌──────▼──────┐
│  manifest │    │   commit    │  root + parent + note
│  codec    │    └──────┬──────┘
└─────┬─────┘           │
      │            ┌────▼────┐
      │            │  HEAD   │  the only mutable byte
      │            └────┬────┘
      │                 │
┌─────▼─────────────────▼─────┐
│         resolver            │  walk a path to a target
└─────┬───────────────┬───────┘
      │               │
┌─────▼─────┐   ┌─────▼──────┐
│ compiler  │   │   hosts    │  one-shot (execve) and resident (map+jump)
│ pack→mfst │   └────────────┘
└───────────┘
                ┌────────────┐
                │   index    │  optional; flattens the walk
                └────────────┘
```

The **object store** holds every blob. The **manifest codec** reads and writes
interior nodes. **Commits** chain roots into a history. **HEAD** names the
current commit. The **resolver** turns a typed path into a target. The
**compiler** turns an author's declaration into stored manifests. The **hosts**
execute what the resolver found. The **index** is a derived cache and is
strictly optional — build it last, and read §7 before deciding you need it.

---

## 2. Build order

Each stage should be independently testable before you start the next.

| Stage | Build | Done when |
|---|---|---|
| 1 | Object store | You can write a blob and read it back by digest; writing it twice is a no-op |
| 2 | Manifest codec | You can round-trip a node with children and get a byte-identical rendering |
| 3 | Commits and HEAD | `init` produces an empty namespace with a root commit |
| 4 | Compiler | A declaration naming files becomes manifests naming digests |
| 5 | Resolver | A typed path reaches the right target, or fails with a useful message |
| 6 | One-shot host | A command actually runs |
| 7 | Resident host | Commands run without a process launch |
| 8 | Index | Only if §7 convinces you |

The ordering is not arbitrary. Stages 1–3 have no dependency on what a command
*is*, so they can be finished and tested with no executables involved at all —
use text blobs. Stage 5 depends on 2 but not on 4: hand-write a manifest to test
the resolver before the compiler exists. Stage 7 depends on nothing except 5,
which is why it can be deferred indefinitely without blocking anything.

---

## 3. Component 1 — object store

**Responsibility.** Map a digest to bytes. Nothing else.

**Interface.** `put(bytes) -> digest`, `read(digest) -> bytes`, `path(digest)`.

**Invariants.**

- An object is immutable once written. There is no update operation.
- Writing an object that exists is a no-op and returns the same digest. This is
  what makes reinstallation idempotent and duplicate content free.
- A reader never observes a partial object. Write to a temporary name *in the
  destination directory* and rename; a rename across filesystems is not atomic.

**Decisions.**

*Digest function.* Any cryptographic hash works. We used BLAKE3-256 because it
is fast on the sizes involved and has no legacy baggage. The digest appears in
every manifest record, so its textual length has a direct cost: at 500 commands
a 64-hex-character digest is 45% of the manifest. Consider storing raw bytes and
interning repeated digests if manifests get large.

*Path layout.* Shard on the first two hex characters. A store with thousands of
objects in one directory is slow to enumerate on some filesystems and unpleasant
to inspect on all of them.

*Permissions.* We set stored objects read-only (`0444`, `0555`). This is
defensible but it bit us: it made a diagnostic that needed to write an extended
attribute impossible. Decide deliberately.

**What we did not build.** Garbage collection. Objects are never reclaimed, and
a compiler that fails partway leaves whatever it had already written. If you
expect churn, design the reachability walk early — it is easy while the format
is small and unpleasant later.

---

## 4. Component 2 — manifest codec

**Responsibility.** Encode and decode an interior node: a list of children, each
with a name, a target, a kind, and a description.

**The description field is the reason this component exists.** If a node did not
carry its children's descriptions, help would have to obtain them from the
children themselves, which means executing every child. That is what Docker's
CLI plugin protocol does, and it is why `docker --help` is slow. Capturing the
description when the namespace is built is the single decision that makes
enumeration cheap.

**Format.** We used tab-separated records, one per line, because a manifest is
read on every invocation and this parses without allocating beyond the strings
retained. JSON is a reasonable alternative if you value the interoperability
more than the parse; the format is not load-bearing.

**Invariants.**

- **Canonical rendering.** Sort children by name before writing. An identical set
  of children must produce an identical digest, or the Merkle property does not
  hold and re-adding an unchanged declaration will appear to change the
  namespace.
- Names come from a restricted alphabet. We used `[a-z0-9_-]`. This is what lets
  a reserved prefix — we used `:` — be collision-proof for the tool's own verbs,
  so `:add` can never be shadowed by something a user installs.

**Field you will not anticipate: `arg0`.** Multi-call binaries select behaviour
from `basename(argv[0])`. Git's dashed commands are the canonical case:
`git-var` and `git-status` are the same executable. A resolver that passes the
name as typed will hand such a binary the wrong identity and it will
misbehave in a way that looks like a resolution bug. The record must be able to
state the argument vector's zeroth element independently of the name under which
the command is reached. A good default is that a command is invoked as its
source file was named, which requires no annotation in the ordinary case.

---

## 5. Components 3 and 4 — commits, HEAD, compiler

**Commits.** A commit names a root manifest, its parent commit, a time and a
note. History is the parent chain. Resist adding a separate log file: it will
disagree with the objects eventually.

**The rewrite.** Placing a child re-renders every manifest from the insertion
point up to the root. This is the whole mechanism — it is what makes the root
digest a name for the entire namespace, and it is why history, rollback and
comparison require no further machinery. It is recursive and about thirty lines.

**Rollback should be append-only.** Commit the older root *forward*, with the
current head as parent, rather than moving HEAD backwards. Nothing becomes
unreachable and the fact of the rollback stays in the record.

**HEAD is the only mutable byte in the system.** Keeping that true is worth some
effort; it means a crash at any point leaves a consistent namespace.

**Compiler.** Authors name files. They must never compute a digest. The compiler
resolves each path to content, hashes it, stores it, and stamps descriptions into
the manifest. Support nesting — a declaration that refers to another declaration
— so a directory tree compiles in one pass.

---

## 6. Component 5 — the resolver, and the parsing rule

**Responsibility.** Given argv, walk to a target and say what remains.

**Make the parsing rule rigid.** This is the decision most likely to be got
wrong, because flexibility here looks free and is not. A flexible rule requires
per-node flag metadata — which flags a node consumes, which it forwards — and
consulting that metadata at resolution time is exactly the coupling the
architecture is trying to remove.

The rule we settled on:

1. The resolver owns exactly `--help` and `-h`, and only while standing on an
   interior node.
2. A token naming a child is consumed and the walk descends. The first token
   that does not name a child ends the walk.
3. Once a terminal is reached, every remaining token is forwarded verbatim,
   `--help` included.

No metadata is consulted to decide who owns an argument, and a command's own
interface is entirely its own. The cost is that the tool cannot offer global
flags like `--verbose` across all commands; we consider that a fair price and
you may not.

**Error messages are part of this component.** A resolver that says "not found"
is much worse than one that says which node it was standing on, what children
that node has, and which of them is within edit distance of what you typed.

---

## 7. Component 6 — hosts

This is where the architecture pays, and where the two decisions are.

### The one-shot host

Resolve, then `execve`. Use `execve`, not `fork` + `wait`: replacing the process
image means signals, exit codes, the terminal and standard input pass through
with nothing to plumb, and no supervising process is left on the stack.

### The resident host

Map programs into the host's address space once; dispatch by jumping to an
address. Measured at 108 ns against 1.83 ms for the one-shot host — a factor of
16,817, with a break-even at 223 dispatches.

**The ABI.** One exported symbol, `int cmd_main(int argc, char **argv)`, with
`argv[0]` the command's own name so the same source builds either way.

**Memoise the address into the routing table entry.** Our first version keyed a
cache by file path and searched it linearly, which cost ~14 µs per dispatch at
256 commands — two orders of magnitude more than the call it was guarding. The
table entry should *be* the address. If you find yourself searching for the
address after you have already found the entry, the design has slipped.

**Map lazily.** Mapping every program at start-up costs 407 ms for 256 programs.
Mapping on first use moves that to roughly 1 ms per command, once, and removes
the fixed cost entirely.

**A mappable command cannot run under the one-shot host at all**, because there
is no address space to map it into. Report this as its own condition; it will
otherwise surface as an obscure execution failure.

### What the resident host costs

Be explicit about this in your own design notes, because it is easy to elide:

- One address space. A fault in any command terminates the host. Process
  isolation is precisely what the 1.83 ms was buying.
- Commands must be position-independent objects, not arbitrary executables. No
  process exit; no assumption of a clean heap between calls; no reliance on the
  process dying to release anything.
- Something must stay alive. A shell integration, a batch runner, a REPL. A
  genuinely single invocation amortises nothing and should use the one-shot
  host.

---

## 8. Component 7 — the index, and why to build it last

A flat index maps a full command path to its target in one probe, replacing a
walk that opens a file per level.

**Build it last, and know what it buys.** Resolution is roughly 1.2% of the cost
of a one-shot invocation. We measured the index at 6.8× faster than the walk it
replaces, and the node lookup inside it at up to 1,125× faster than the linear
scan it replaces, and the end-to-end effect was 2.47 ms against 2.50 ms — that
is, none.

It is still worth building, for two reasons that are not latency: it is what the
resident host resolves through, and at a few hundred commands the whole table
fits in cache, which makes the namespace something you hold rather than
something you read. But if you build it expecting the one-shot host to get
faster, you will be disappointed, and you will have spent the effort in the
wrong place.

---

## 9. The load-bearing decisions

| Decision | Consequence if you choose otherwise |
|---|---|
| Interior nodes are data, not programs | Depth costs a process launch per level; the tree can only be walked by running it; a resident host becomes impossible |
| Descriptions captured at build time | Help must execute every child to ask what it does |
| Canonical (sorted) manifest rendering | Digests are unstable; re-adding an unchanged declaration appears to change the namespace |
| Restricted name alphabet | No collision-proof prefix for the tool's own verbs |
| Rigid parsing rule | Resolution needs per-node flag metadata, reintroducing the coupling |
| `execve`, not `fork`+`wait` | Signal, exit-code and terminal plumbing you must write and will get wrong |
| Address memoised into the table entry | A per-dispatch search that costs more than the dispatch |
| A record kind for programs you cannot store | The namespace cannot describe most of an installed system |

---

## 10. Failure modes to design against

Every one of these was hit during implementation.

**Programs that cannot be relocated.** A hardened operating system may refuse to
execute a binary from any path but its original. On macOS, binaries whose
signature carries a platform identifier are killed with `SIGKILL` before
executing an instruction. This is not an edge case: 991 of 1,157 commands in our
corpus are affected. **Design the third record kind — a program named by path,
not stored, integrity unverifiable — in from the beginning.** Retrofitting it
touches the codec, the compiler, the resolver and both hosts.

**Programs that cannot be read.** Set-user-identity binaries cannot be hashed. A
compiler that treats a read failure as fatal will abort partway through a
directory and leave the store holding whatever it had already written.

**A first execution that costs 100 ms.** On the platform we measured, a
never-before-executed inode costs ~95 ms on first execution, flat with respect
to binary size. Content addressing guarantees every newly ingested program is a
new inode, so this is paid once per command, on the user's first use. We found
no way to pay it in advance short of executing the program, which is not an
acceptable installation step for code you did not write. Budget for it.

**Silent fallbacks.** Three times, a fast path failed and fell back to the slow
path without reporting anything, and the resulting measurement was of the slow
path compared with itself. In one case the index encoded string offsets relative
to its string region while the reader computed them relative to the file, so
every lookup missed. **If you build a fast path with a fallback, make the
fallback observable** — count it, log it, or fail loudly under a flag. Otherwise
you cannot tell a working optimisation from an absent one.

**Benchmarks that measure nothing.** Time nothing you have not first confirmed
runs. A harness that executes a nonexistent path reports the cost of forking and
exiting: fast, stable, and meaningless. Redirect standard input as well as
output, or a command that reads to end-of-file will hang forever. In a shell,
`$?` after a pipeline is the last command's status, which will hide a `SIGKILL`.

---

## 11. Minimum viable

If you want the smallest thing that demonstrates the architecture:

1. Object store with `put` and `read`. ~90 lines.
2. Manifest codec, one kind of terminal only. ~120 lines.
3. Compiler for a flat declaration, no nesting. ~70 lines.
4. Resolver plus a one-shot host. ~160 lines.

That is roughly 440 lines and gives you a working namespace with content
addressing and cheap help. Commits add history for about 100 more. The resident
host is another 150 and is where the performance result is. The index is 200 and
you do not need it until the resident host exists.

Our implementation splits along a cost boundary rather than a functional one:
the resolver and resident host are ~380 lines of C, and everything that mutates
the namespace — compiler, hashing, commits, help rendering — is ~1,000 lines of
Rust that the C path executes for anything it does not own. The split is worth
roughly 0.7 ms of avoided language-runtime initialisation on a path where the
total is about 2 ms. It is optional, and both halves read the same format so a
bug in either shows up as a disagreement between them.

---

## 12. How to know it works

- Re-adding an unchanged declaration produces an unchanged root digest and no
  commit.
- Changing one terminal program changes that record's digest, its parent's, and
  the root's — and nothing else.
- Rollback to the preceding commit restores the previous program, verified by
  digest rather than by behaviour.
- Help at a node with several hundred children costs about the same as help at a
  node with three, and spawns no child processes.
- A command that reads standard input, run through the resolver, still reads
  standard input.
- A command's own `--help` reaches the command, not the resolver.
- Exit codes propagate unchanged.
