# graft and git

A comparison with the closest prior art. Git is not merely similar to this
design; it is the same object model, arrived at twenty years earlier and applied
to a different subject. This document sets out where the two coincide, where
they diverge, and why almost every divergence follows from a single decision.

All measurements below use the same input on the same machine: the 169 command
binaries shipped in Git 2.50.1's private command directory, ingested once by
`git add` into a fresh repository, and once by `graft :add` into a fresh
namespace.

---

## 1. The claim

**graft is git's object model applied to a command namespace instead of to a
working tree.**

Blob, tree, commit, HEAD; content addressing; a sharded object directory;
immutability; deduplication by digest — all of it is git's, and none of it is
original here. The interesting question is therefore not what the two have in
common but what changes when the thing being versioned is an *interface* rather
than a *directory*, and what a store must give up when its objects have to be
executed rather than checked out.

---

## 2. What is the same

| git | graft | Role |
|---|---|---|
| blob | `leaf` / `obj` object | terminal content, named by digest |
| tree | manifest | interior node listing children by digest |
| commit | commit | a root plus a parent plus a note |
| `HEAD` | `HEAD` | the single mutable reference |
| `.git/objects/ab/cdef…` | `objects/ab/cdef…` | two-character sharding |
| loose object immutability | object immutability | no update operation exists |
| dedup by digest | dedup by digest | identical content is one object |

The correspondence is close enough to be checked rather than asserted. Given
identical input:

| | git | graft |
|---|---|---|
| files ingested | 169 | 169 |
| bytes presented | 1.0 GB | 1.0 GB |
| **distinct terminal objects** | **27** | **27** |
| total objects incl. interior | 30 | 32 |

Both systems discovered, without being told, that Git ships 169 command binaries
of which only 27 are distinct. Git's own tree makes the duplication visible
directly:

```
100755 blob fc2c1c7005d3b11118dab7d6834b9586ba4cb6e5	git-add
100755 blob fc2c1c7005d3b11118dab7d6834b9586ba4cb6e5	git-am
```

This is not a coincidence of implementation. It is the same construction
producing the same result, and it is the strongest evidence that the object
model is git's rather than a parallel invention.

---

## 3. The one divergence everything else follows from

**Git materialises its objects before use. graft executes them in place.**

Git's store is a repository you check *out* from. Nothing in `.git/objects` is
ever run; `git checkout` inflates content into a working tree, and the working
tree is what the operating system sees. graft's store has no working tree. The
object at `objects/ed/02c5…` is the program, and the kernel executes it from
there.

The demonstration is short:

| | graft object | git object |
|---|---|---|
| file mode | `-r-xr-xr-x` | `-r--r--r--` (loose) |
| executed directly | `git version 2.50.1 (Apple Git-155)` | — |
| after `git gc` | unchanged | **not a file at all**; inside a packfile |

Five consequences follow, and every one of them is a cost graft pays and git
does not.

### 3.1 graft cannot compress

Git zlib-compresses loose objects. graft cannot: a compressed object is not an
executable image.

| | Store size |
|---|---|
| git, loose objects | 22.4 MB |
| git, after `git gc --aggressive` | 11.1 MB |
| graft | 43 MB |

Git achieves 2.0× by delta-compressing 27 near-identical binaries against one
another. This is exactly the case where delta compression should excel, and it
is structurally unavailable to graft. A namespace of similar programs is
therefore roughly four times the size of the equivalent repository.

### 3.2 graft cannot pack

Packing is not merely compression; it consolidates many objects into one file
with an index. That would remove the property graft depends on — that each
object is a distinct file the kernel can execute — so the entire packfile
mechanism, along with its network protocol, is closed off.

### 3.3 Executable permission is part of the store

graft stores objects `0555`. Git stores mode in the *tree entry* (`100755`
versus `100644`), not on the object, because the object is not the thing that
gets run. This is a small difference with a sharp edge: making objects
read-only prevented a diagnostic that needed to write an extended attribute to
one of them.

### 3.4 graft pays a first-execution penalty git never sees

On the measured platform, an inode that has never been executed costs
approximately 95 ms on first execution, flat with respect to binary size.
Content addressing guarantees that every newly ingested program is a new inode.
Git never pays this because git never executes anything from its store.

### 3.5 graft is subject to relocation policy git is not

A hardened operating system may refuse to execute a binary from any path but its
original. On macOS, 991 of 1,157 surveyed system commands are affected: copied
into a content-derived path, they are terminated with `SIGKILL` before executing
an instruction. Git can hold those same bytes as blobs quite happily, because it
never asks the kernel to run them.

This is the origin of graft's third record kind, `ref`, which names a program by
absolute path rather than storing it. Git's nearest analogue is the gitlink
(mode `160000`), a tree entry naming a commit that the containing repository
does not hold — an entry that points outside the store. The parallel is real but
partial: a gitlink is an intentional reference to another repository, whereas a
`ref` is a concession to a program the store is forbidden to hold.

### 3.6 graft does not verify, and cannot cheaply

Git verifies object integrity on read and offers `git fsck` for a full walk.
graft does neither: it resolves a path to an object path and executes it,
trusting the mapping. Verifying would mean hashing a 7.6 MB binary before every
invocation, which costs more than the invocation. This is a genuine weakness
relative to git and not one the design currently answers. A periodic `fsck`
equivalent would be straightforward and does not exist.

---

## 4. What a manifest carries that a tree does not

| | git tree | graft manifest |
|---|---|---|
| entry size | 41 B | 120 B |
| for 169 entries | 6,975 B | 20,290 B |
| digest encoding | 20 raw bytes | 67 hex characters |
| per-entry mode/kind | filesystem mode (`100755`) | dispatch kind (`node`/`leaf`/`obj`/`ref`) |
| description | — | present |
| `argv[0]` override | — | present |

graft's manifest is roughly three times heavier per entry. Thirty-five of the
seventy-nine additional bytes are simply hexadecimal encoding of a digest that
git stores in binary, which is waste and should be fixed. The remainder buys two
things git deliberately does not have.

**A description.** A git tree cannot tell you what a blob does; nothing in the
object model has anywhere to put that. Any command-line interface built directly
on git trees would have to store descriptions elsewhere, or execute each binary
to ask — which is precisely what Docker's plugin protocol does and what makes
its help slow. Capturing the description in the interior node is the single
decision that makes enumeration cost one read.

**A dispatch kind rather than a filesystem mode.** Git's `100755` says how a
file should appear in a working tree. graft's `obj` versus `leaf` says *how to
reach the code* — map it, or execute it — and `ref` says *the store does not
hold this*. These are not filesystem facts, and there is no slot in a git tree
that means them.

The general statement: git's tree is a model of a directory; graft's manifest is
a model of an interface. Both are Merkle nodes; they describe different things.

---

## 5. What git has that graft does not

- **A real DAG.** Git commits may have several parents, which is what makes
  merging possible. graft's history is a linear chain. There is no technical
  obstacle to branches — a branch of a namespace is an alternative command
  environment, which is a plainly useful idea — but none exists.
- **Named references.** Git has `refs/heads`, `refs/tags` and a remote-tracking
  namespace. graft has `HEAD` and nothing else.
- **A transfer protocol.** Git's fetch negotiates which objects a client lacks
  and sends only those. This is exactly the mechanism graft's unbuilt lazy fetch
  requires, and graft should adopt its shape rather than invent one.
- **Verification.** `git fsck`, and integrity checking on read.
- **Packing and delta compression**, discussed above; unavailable rather than
  merely absent.
- **Scale.** Git routinely handles repositories with millions of objects. The
  largest namespace measured here holds 808. No claim is made about graft's
  behaviour beyond that.

---

## 6. The dashed-command question

Git once shipped its subcommands as separate binaries dispatched by a front-end,
and moved away from it. Since graft is a return to that model, the reasons for
its abandonment deserve a direct answer.

| Git's objection | Whether it applies here |
|---|---|
| Namespace pollution: 169 `git-*` binaries in a `PATH` directory | Does not apply. Objects live in a content-addressed store that is not on `PATH`; the only name exposed is `graft`. |
| Link bloat: every binary statically bound the common library | Addressed structurally. Content addressing reduced 169 binaries to 27 objects without configuration, measured above. |
| Cost of a process launch per dispatch level | Addressed by construction. Interior nodes are data, not programs, so depth costs file reads rather than process launches. |

The three objections are answerable. It is worth stating what git gained by
moving to built-in commands that graft's one-shot host gives up: a single
process for the whole tool, and therefore one program image loaded rather than
two. That difference is measured below and is real.

---

## 7. Measured dispatch

| Path | Cost |
|---|---|
| the real git binary, executed directly | 4.12 ms |
| `graft git version` | 6.02 ms |
| `/usr/bin/git version` | 10.38 ms |

graft adds 1.9 ms to a direct invocation — one additional program image, which
is the price of the front-end. It nonetheless beats `/usr/bin/git` by 1.7×, but
not for any architectural reason: `/usr/bin/git` links `libxcselect.dylib` and
is a shim that resolves the active developer directory before executing the real
binary. graft points at the real binary and skips it. The honest comparison is
against the 4.12 ms figure, and against that graft is slower.

Enumeration is the one place graft is faster for a structural reason:

| | Cost |
|---|---|
| `graft git --help`, 166 children | 3.36 ms |
| `git help -a`, 169 commands | 12.27 ms |

graft reads one manifest. Git assembles the list inside a program it must first
load.

---

## 8. What each is for

Git versions the content of a directory hierarchy, for people, at large scale,
with concurrent history and a distribution protocol. Its objects are inert by
design, which is what lets it compress them, pack them, transfer them
efficiently and verify them cheaply.

graft versions an interface, so that it can be enumerated without being
executed, composed from parts by different authors, and dispatched into. Its
objects are live by necessity, which costs it compression, packing, cheap
verification, and immunity from the operating system's opinions about which
binaries may run where.

The two are not competitors, and the design here is best understood as the
observation that git's object model transfers to a subject git did not apply it
to — with a bill attached, itemised in §3.

---

## 9. What graft should take from git

In rough order of value:

1. **The fetch protocol's shape.** Lazy fetch is graft's principal missing
   feature and git has already solved the negotiation.
2. **An `fsck` equivalent.** Verification is currently absent, and a periodic
   full walk is cheap and easy.
3. **Named references and branches.** An alternative command environment is a
   natural and useful object, and `HEAD`-only is an unnecessary limitation.
4. **Binary digests in interior nodes.** Thirty-five bytes per entry of the
   manifest's size advantage over a git tree is pure hexadecimal waste.

And what it cannot take: packing, and with it delta compression and efficient
transfer of the objects themselves. Executable-in-place and packed are mutually
exclusive, and graft has already spent that choice.
