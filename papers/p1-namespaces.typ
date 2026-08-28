#import "tmpl.typ": paper, tbl

#show: paper.with(
  title: "Command Namespaces as Content-Addressed Data: Externalising the Structure of a Command-Line Interface",
  authors: (
    (name: "Dean", affiliation: "Eigen", email: "dean@eigen.codes"),
  ),
  abstract: [
    A command-line interface conventionally embeds its command tree inside the
    program that implements it: the tree is a data structure private to a
    process, reachable only through that process. We describe an alternative in
    which the tree is externalised as a persistent, content-addressed data
    structure, and the programs it names are stored beside it. Interior nodes
    become records rather than code, which reduces resolution to reading files
    and reduces execution to a single hand-off at the leaf. Because interior
    nodes carry the description of each child, help and enumeration require no
    child process, in contrast with plugin architectures that interrogate each
    plugin at display time. Deriving each node's identity from the identities of
    its children makes the root a name for the whole namespace, from which
    history, rollback and comparison follow without further mechanism. We report
    an implementation and its behaviour on a corpus of 1,157 commands drawn from
    a production version-control system and from two system binary directories.
    Content addressing reduced the corpus to 35 stored objects, chiefly because
    the version-control system ships 169 command binaries of which only 27 are
    distinct. We also report two structural findings that the corpus forced:
    interior records must be able to specify the argument vector's zeroth
    element, because multi-call binaries dispatch on it; and a namespace must be
    able to name programs it cannot store, because a hardened operating system
    refuses to execute some binaries away from their original path.
  ],
  keywords: [command-line interfaces, content-addressed storage, Merkle trees, software deployment, program dispatch],
)

= Introduction

The structure of a command-line interface is almost always internal to a
program. A tool that offers `remote add` and `remote remove` holds those names
in a table, a tree of parser objects, or a chain of conditionals, and that
structure is reachable only by running the program. The arrangement is so
ordinary that its consequences are rarely stated. Enumerating the interface
requires executing it. Comparing two versions of the interface requires
executing both. Composing an interface out of parts supplied by different
authors requires those parts to agree on a plugin protocol, and usually on a
language.

This paper examines the alternative. We treat the command tree as a persistent
data structure stored outside any program, and treat the programs as objects the
structure points at. An interior node is a record listing its children by
cryptographic hash together with a short description of each; a terminal node
names an executable. Resolution becomes a sequence of file reads, and execution
becomes a single hand-off once resolution has finished.

The design is not novel in its parts. Storing subcommands as separate binaries
is how Git originally worked and how its plugin mechanism still works
@gitdoc. Content-addressed immutable stores are the basis of Nix @dolstra2006.
Deriving a parent's identity from its children is Merkle's construction
@merkle1987. What we examine is the combination, and specifically what follows
from making the _namespace itself_, rather than the packages it draws on, the
addressed object.

Our contributions are: a wire format and dispatch rule for such a namespace
(§3); an implementation split across a resolution path and a mutation path
(§4); an evaluation on a corpus of 1,157 real commands (§5); and two structural
results that the corpus forced rather than confirmed --- the need for an
explicit `argv[0]`, and the need for a record kind that names programs the store
cannot hold (§5.3, §5.4).

We are careful in §6 about what this does not buy. In particular, it confers no
dispatch-speed advantage over conventional frameworks under the usual
one-process-per-invocation execution model; a controlled experiment showing this
is reported separately.

= Background and related work

== Subcommands as separate binaries

Git shipped its subcommands as separate executables in a private directory,
dispatched by a small front-end. The arrangement was later reduced in scope: the
namespace pollution and the link-time cost of statically binding the common
library into every binary were judged not to be worth it, and the built-in
commands were folded into a single executable. The dashed form survives as the
extension mechanism. Notably, the historical arrangement had no manifest;
enumerating the commands meant listing a directory, and no description was
available without either a separate documentation path or executing something.

BusyBox is the dual construction: one binary reachable under many names, which
dispatches on the zeroth element of the argument vector @busybox. It obtains a
single download and shared code, at the cost of one language and lock-step
versioning of every command. The mechanism matters here for a different reason,
discussed in §5.3.

== Discovery in plugin architectures

Docker's command-line plugin specification requires each plugin to answer a
reserved subcommand, `docker-cli-plugin-metadata`, with a JSON document giving
its vendor, version and short description @dockerplugins. Help at the top level
therefore executes every installed plugin. This is the direct cost of having no
place to record a description other than inside the plugin, and it is the cost
that a manifest avoids.

== Content-addressed deployment

Nix stores build results under paths derived from a hash and never mutates them,
and obtains rollback by keeping numbered generations of a symbolic-link tree
@dolstra2006. The comparison is instructive because the product of a Nix
environment is a flat `PATH`: an unordered set of names with no hierarchy, no
descriptions and no identity of its own. There is no hash denoting "the command
tree I am currently using", and composition is at the granularity of packages
rather than of commands. Nix addresses packages; the design here addresses the
namespace.

== Framework-internal command tables

Cobra, clap, click and argparse all construct one command object per subcommand
during start-up, before dispatch or help can occur @cobra. The structure is
therefore rebuilt on every invocation and discarded on exit. This is cheap ---
we measure the cost in a companion paper --- but it is inherently private: no
other program can read the tree without running the tool.

= Design

== Objects and the store

Every object is named by its BLAKE3-256 digest @blake3, rendered as `b3:` and 64
hexadecimal characters. Manifests, commits and executables occupy one store,
sharded on the first two hexadecimal characters. Objects are written to a
temporary name in the destination directory and renamed into place, so a reader
never observes a partially written object under its final name. Writing an
object that already exists is a no-operation, which makes re-installation
idempotent and makes duplicate content free.

== Manifests

An interior node is a manifest: a sequence of tab-separated records, one per
line. We chose a line-oriented format over JSON because a manifest is read on
every invocation and the parse should not allocate beyond the strings retained.

```
graft-manifest	1
desc	Feed the animals
origin	demo/feed@v1
node	animal	b3:db53...	0	Feed a specific animal
obj	list	b3:99d6...	33368	List the animals you can feed
```

Each record carries a kind, a name, a target, a size, an optional `arg0`, and a
description. Names are restricted to `[a-z0-9_-]`. Children are sorted by name
before rendering, because an identical set of children must produce an identical
digest for the Merkle property to hold.

The description is the load-bearing field. It is captured when the namespace is
built, from a declaration written by the author, and is therefore available to
help and enumeration without executing anything.

== Three kinds of terminal node

#tbl(
  caption: [Terminal record kinds and their properties.],
  cols: (auto, auto, auto, auto),
  header: ([Kind], [Storage], [Hand-off], [Integrity]),
  [`obj`], [in the store], [mapped into a host address space], [content-addressed],
  [`leaf`], [in the store], [`execve`], [content-addressed],
  [`ref`], [left in place; named by absolute path], [`execve`], [none],
)

The distinction between `leaf` and `ref` is forced rather than chosen, and is
the subject of §5.4. The distinction between `leaf` and `obj` concerns the
execution model and is treated in a companion paper; for the present purpose it
is enough that the namespace records which of the two a given command is.

== Commits

Placing a child re-renders every manifest from the insertion point to the root.
The root digest therefore names the entire namespace exactly. A commit records
that root, the previous commit, a timestamp and a note:

```
graft-commit	1
root	b3:74d1...
parent	b3:82c3...
time	1787870108
note	add demo/feedpack at feed
```

History is the parent chain. There is no separate log to fall out of step with
the objects, and `HEAD` --- a single line naming the current commit --- is the
only mutable byte in the system. Rollback is implemented by committing an
earlier root forward with the current head as parent, so that the fact of a
rollback is itself recorded and nothing becomes unreachable.

== The dispatch rule

Argument parsing is deliberately rigid, because a flexible rule requires
per-node flag metadata and that metadata is what the design is trying to avoid
needing at resolution time.

+ The resolver owns exactly `--help` and `-h`, and only while standing on an
  interior node.
+ A token naming a child is consumed and the walk descends. The first token that
  does not name a child ends the walk.
+ Once a terminal node is reached, every remaining token is forwarded verbatim,
  `--help` included.

The consequence is that no metadata is consulted to decide who owns an argument,
and a command's own interface is entirely its own.

= Implementation

The implementation is divided along a cost boundary rather than a functional
one. A resolution path, 340 lines of C, reads the namespace and hands off. A
mutation path, roughly 900 lines of Rust, compiles author declarations into
manifests, hashes and stores objects, writes commits and renders help. The
resolution path executes the mutation path for anything it does not own. The
split is justified in the companion measurement paper; here it matters only in
that both read the same format, and a bug in either is visible as a
disagreement.

Authors write a _pack_: a declaration naming files rather than hashes.
Compilation resolves each path to content, hashes it, stores it, and stamps the
descriptions into the manifest. Pack records may nest, so a directory tree of
declarations compiles to a manifest tree in one pass.

= Evaluation

Measurements were taken on macOS 15.7.5 running on Apple silicon.

== Corpus

We mapped three sources into one namespace: the private command directory of
Git 2.50.1 as shipped by Apple, and the contents of `/usr/bin` and `/usr/sbin`.

#tbl(
  caption: [Corpus composition. Construction took 2.8 s.],
  cols: (auto, auto, auto, auto),
  header: ([Source], [Commands], [Stored], [Referenced]),
  [Git private command directory], [166], [166], [0],
  [`/usr/bin`], [786], [0], [786],
  [`/usr/sbin`], [205], [0], [205],
  [Total], [1,157], [166], [991],
)

The whole namespace occupies 35 objects. The reduction is not evenly
distributed: Git ships 169 command binaries of which only 27 are distinct, 140
of them being byte-identical copies of one file. The store discovered this
without being told, because identity is derived from content.

== Manifest size and help cost

#tbl(
  caption: [Manifest size against child count.],
  cols: (auto, auto, auto),
  header: ([Node], [Children], [Manifest]),
  [root], [3], [321 B],
  [git], [166], [19,299 B],
  [`/usr/sbin`], [205], [20,133 B],
  [`/usr/bin`], [786], [75,080 B],
)

Records cost 95--115 bytes each, the majority of which is a 67-character
hexadecimal digest repeated in full. Storing digests as raw bytes and
deduplicating them across records would reduce this substantially; the compiled
alternative is measured in the companion paper on dispatch cost.

Rendering help at a node required 3.20 ms with three children, 3.36 ms with 166,
and 3.74 ms with 786. A 262-fold increase in breadth cost 0.54 ms. The
comparison of interest is not against another namespace but against the
enumerating alternative: `git help -a`, which lists 169 commands from within the
program, required 12.27 ms.

== An explicit zeroth argument is required

Constructing the Git namespace produced commands that resolved correctly and
then behaved incorrectly. `git var GIT_AUTHOR_IDENT`, dispatched through the
namespace, reported that `GIT_AUTHOR_IDENT` was not a Git command.

The cause is that Git's command binaries are multi-call in the BusyBox sense:
`git-var` and `git-status` are the same executable, which selects its behaviour
from `basename(argv[0])`. A resolver that passes the name as typed supplies
`var`, the binary fails to recognise itself, and falls back to interpreting the
following argument as a subcommand.

This is not a property of Git. It is a property of any namespace that names
binaries it did not itself write, and it means an interior record must be able
to state the argument vector's zeroth element independently of the name under
which the command is reached. We adopted the rule that a terminal node is
invoked as its source file was named, which requires no annotation in the common
case and produced correct behaviour for all 166 Git commands.

== A namespace must be able to name what it cannot store

Mapping `/usr/bin` produced a namespace in which resolution succeeded and
execution was terminated by the kernel with `SIGKILL`, without output, before
any instruction of the target ran.

The controlled comparison is given in Table 5. The determining property is
whether the binary's code signature carries a platform identifier, which marks
it as validated against the kernel's trust cache.

#tbl(
  caption: [Executing a binary from its original path and from a copy.],
  cols: (auto, auto, auto, auto),
  header: ([Binary], [Signature], [Original], [Relocated copy]),
  [`/usr/bin/uname`], [platform identifier 16], [exit 0], [`SIGKILL`],
  [`git-core/git-add`], [ordinary Apple signature], [exit 0], [exit 0],
)

The consequence for the design is structural. A content-addressed store cannot
hold `/bin`, `/sbin`, `/usr/bin`, `/usr/sbin` or `/usr/libexec` on this
platform, and 991 of our 1,157 commands are therefore recorded as references:
named by absolute path, resolvable, executable, and outside the Merkle tree
entirely. A namespace of this kind must accommodate programs it cannot
authenticate, which is what `PATH` has always done, rather than treating them as
an error.

== Determinism and history

Re-installing an unchanged declaration produced an unchanged root digest and no
commit. Replacing one 33,480-byte terminal program with a 42-byte one changed
that record's digest, its parent's digest and the root digest, and rollback to
the preceding commit restored the original program, verified by size and by
digest.

= Discussion

The evaluation supports a narrow set of claims. Externalising the tree makes
enumeration cheap and independent of the programs, makes duplicate content free,
and makes the namespace a nameable, comparable, revertible object. It also makes
the namespace legible to programs other than the one that owns it, which is the
precondition for composing a tree out of subtrees from different authors.

It does not make dispatch faster. Under the conventional model, in which each
invocation is a fresh process, resolution is a small fraction of the cost and
the arrangement described here is at best neutral. We consider it important to
state this plainly, because the structural argument is often presented as though
it were also a performance argument, and it is not.

The design's dependence on descriptions being captured at build time deserves
scrutiny. It trades a runtime cost --- Docker's per-plugin interrogation --- for
a staleness risk: a manifest can disagree with the program it names, and nothing
detects this. Content addressing bounds the damage, in that the manifest names a
specific program rather than whatever currently occupies a path, but only for
stored terminals and not for references.

= Limitations

Measurements are from a single machine, a single operating system version and a
single processor architecture. The relocation result in §5.4 is specific to
macOS; we expect the corresponding Linux result to differ substantially, and we
have not measured it. Objects are never reclaimed, and a failed installation
leaves whatever it had already stored. There is no removal operation and no
shell completion, although the manifests make the latter inexpensive. The
corpus, while drawn from real software, was assembled mechanically from
directories rather than curated, and its 991 references exercise the reference
path far more heavily than a hand-built namespace would.

= Conclusion

Making a command tree a content-addressed data structure rather than a private
structure inside a program is a small change with several consequences that do
not require further mechanism: enumeration without execution, deduplication
without configuration, and a namespace that can be named, diffed and reverted.
Two of the results reported here were not anticipated. Multi-call binaries make
the zeroth argument part of the interface between a namespace and the programs
it names. And a hardened operating system can refuse to execute a program away
from its original location, which obliges a content-addressed namespace to
accommodate a class of commands whose integrity it cannot establish.

#bibliography("refs.bib", title: "References", style: "institute-of-electrical-and-electronics-engineers")
