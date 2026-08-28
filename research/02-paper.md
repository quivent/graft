# A CLI is a data structure with two hosts

## Thesis

A command-line interface is usually built as a program that contains its
commands. This paper describes building it the other way round: the command
tree is a **data structure** — a merkle DAG of content-addressed records — and
the programs are things it points at.

That inversion is worth doing for one measured reason. Dispatching a command
costs **1.64 ms** when the operating system must load a program, and **108 ns**
when it need not. Every optimisation available inside the first model —
assembly, mmap, packed indexes, perfect hash lookup — is bounded at about 1%,
because routing is 1.2% of the cost and program loading is the rest. The tree
being data rather than executables is what makes the second model expressible
at all.

## 1. What dispatch actually costs

Measured on macOS 15.7.5, Apple silicon, warm.

| | |
|---|---|
| `fork` + `exit`, no program image loaded | 0.63 ms |
| C `main(){return 0;}` | 2.37 ms |
| resolving a path through six manifest files | 0.0425 ms |

Loading a program dominates by three orders of magnitude. This is dyld, not the
kernel: a genuinely static binary — `LC_UNIXTHREAD`, no dylibs, ad-hoc signed —
is refused outright by macOS, exiting 137 without executing an instruction,
while a byte-equivalent dyld-linked version runs. dyld is mandatory here, so
the floor is a platform decision rather than a hardware one. On Linux the same
work is roughly 0.05 ms.

The consequence is that **routing is not where the time is**, and the following
optimisations are all real and all irrelevant:

| Optimisation | At the component | End to end |
|---|---|---|
| hash-table node lookup vs linear scan, 500 commands | 1125× | none |
| flat index: one read + one probe vs a six-file walk | 6.8× | 2.47 vs 2.50 ms |
| hand-written assembly vs C | 2.25 vs 2.37 ms | none |
| mmap vs `read()` for manifests | mmap loses | — |

## 2. The structure

A non-leaf node is a **manifest**: a stored record listing its children by
hash, with each child's description captured at compile time. Three properties
follow.

**Nodes are data, not programs.** A dispatcher walks the whole depth in memory.
Help at any node is one file read; nothing is executed to ask a child what it
does. (Docker's CLI-plugin model does the opposite, exec'ing every plugin with
`docker-cli-plugin-metadata` at help time.)

**Every object is named by its BLAKE3 hash.** Manifests, commits and programs
share one store. Identical content is one object: git ships 169 dashed binaries
that are 27 distinct files, and the store collapses them without being told.
Mapping git, `/usr/bin` and `/usr/sbin` yields 1157 commands in 35 objects.

**Every mutation is a commit.** Placing a child re-renders every manifest from
the insertion point to the root, so the root hash names the entire namespace
exactly. History, rollback, diffing and reproducibility are structural rather
than features. `HEAD` is the only mutable byte.

## 3. Two hosts, one namespace

Because a path resolves to an *addressable object* rather than to a code path
inside a program, the same namespace serves two execution models. Which one you
get is a property of the host, not of the tree.

**The one-shot host** resolves and `execve`s. One process runs two programs in
sequence; signals, exit codes, the tty and stdin pass through with nothing to
plumb. Isolation is complete. Cost: ~1.64 ms per command.

**The resident host** maps programs into its own address space once and
thereafter reaches them by jumping to an address memoised in the routing table.
Cost: 108.5 ns per command, of which 71 ns is the hash and probe and the rest
is line parsing.

| | |
|---|---|
| mapping setup, 256 programs | 407.7 ms, once |
| steady-state dispatch | 108.5 ns |
| fork + exec, same commands | 1,825,188 ns |
| ratio | **16,817×** |
| breakeven | 223 dispatches |

At 256 commands the routing table is 2,048 bytes — one page, and small enough
to stay resident in L1. The namespace stops being something you read and
becomes something you hold.

## 4. Two tiers, by necessity

A program can only be jumped to if it can be mapped into the host's address
space, and most programs cannot.

A standalone executable (`MH_EXECUTE`) assumes it owns the process: its own
stack, its own dyld session, its own `main`. Only a position-independent shared
object exporting a known entry symbol can be called into. Separately, macOS
binaries carrying `Platform identifier` are validated against the kernel trust
cache and are **SIGKILLed on relocation** — `/usr/bin/uname` copied to `/tmp`
returns 137 and prints nothing, while Xcode's `git-add`, which has no platform
identifier, relocates fine.

So the split is not about trust or policy. It is about **who built the
command**:

| Kind | Storage | Dispatch | Integrity |
|---|---|---|---|
| `obj` | in the store | map once, then jump | content-addressed |
| `leaf` | in the store | `execve` | content-addressed |
| `ref` | left in place, named by path | `execve` | none |

In the corpus, 991 of 1157 commands are refs. `PATH` has always been tier two —
a list of names for programs you do not own. The new tier is the one you do.

An `obj` cannot run under the one-shot host at all, because there is no address
space to map it into; graft reports this rather than failing obscurely.

## 5. What it costs

- **Shared address space.** A crashing command takes the host down. Process
  isolation is precisely what the 1.64 ms buys.
- **An ABI.** Commands become position-independent objects exporting
  `cmd_main`, not arbitrary executables. Polyglot survives only where a
  language emits a C-ABI shared object.
- **A resident host.** Something must stay alive — a shell integration, a
  daemon, or the CLI itself while running a script or REPL. A genuinely
  one-shot invocation amortises nothing.
- **Cold inodes.** The first execution of a never-run inode costs ~95 ms, flat
  across a 128× range of binary sizes, which rules out signature hashing. Only
  actual execution warms it. Content-addressing guarantees every newly grafted
  program is a fresh inode.

## 6. Related work

**git's dashed commands** are the original form: `git-commit` as a separate
binary in libexec. git moved away from it over namespace pollution and link
bloat, retaining the form only for plugins. It never had a manifest, so help
required enumerating and executing.

**busybox** is the dual: one binary, many names, dispatch on `argv[0]`. It gets
a single download and shared code, at the price of one language and lockstep
versioning. graft's `arg0` field exists because git's binaries are multi-call in
exactly this way.

**Docker CLI plugins** solve discovery by executing every plugin at help time.
That is the cost the compile-time manifest avoids.

**Nix** provides an immutable store, closures and generation rollback — but its
product is a flat `PATH`: a bag of names with no structure, no hierarchy, no
descriptions and no identity. There is no hash for "my command tree", and
composition is at package granularity. Nix addresses packages; this addresses
the namespace.

**cobra, clap, click, argparse** all construct a command object per subcommand
at startup. A controlled test — one Go binary, only the count varying — shows
this costs almost nothing: 10 commands 3.02 ms, 2000 commands 3.77 ms. Flat
scaling is therefore parity with the incumbent, not an advantage.

## 7. Unresolved

- **Integrity for refs.** 991 of 1157 commands sit outside the merkle tree
  entirely. A namespace that cannot verify most of itself is half a design.
- **Cold start**, above; no safe warming path was found. `codesign -v`,
  clearing extended attributes and re-signing all failed. Only execution works,
  and executing freshly installed third-party code is not an install step.
- **Lazy mapping**, which would erase the 407 ms setup: map on first call, so a
  command costs ~1 ms once and 108 ns thereafter.
- **Isolation for mapped commands.** Whether a middle tier exists — mapped but
  sandboxed — is open.
