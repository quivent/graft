#import "tmpl.typ": paper, tbl

#show: paper.with(
  title: "Relocation and Residency Limits on a Hardened Operating System: Consequences for Content-Addressed Program Storage",
  authors: (
    (name: "Dean", affiliation: "Eigen", email: "dean@eigen.codes"),
  ),
  abstract: [
    Content-addressed software stores assume that a program can be moved to a
    path derived from its digest and executed there. We report four measured
    limits on that assumption on macOS 15.7.5 running on Apple silicon, and
    trace their consequences for the design of such a store. Binaries whose code
    signature carries a platform identifier are terminated by the kernel with
    `SIGKILL`, before any instruction executes, when run from any path other
    than their original one; in a directory survey, this class covers 991 of
    1,157 system commands. Statically linked executables are refused entirely,
    so the cost of dynamic linking --- approximately 1.7 ms per program load ---
    cannot be avoided by any means available in user space. The first execution
    of a previously unexecuted inode costs 94--148 ms, and this cost is flat
    across a 128-fold range of binary sizes, which excludes signature hashing as
    an explanation; we were unable to find a means of paying it in advance short
    of executing the program. Finally, a standalone executable cannot be mapped
    into a foreign address space at all, so residency is available only to
    programs deliberately built as shared objects. Taken together these limits
    force a two-tier design in which integrity and residency are available for
    programs the store builds, and neither is available for programs it merely
    names. We argue this is not a defect to be worked around but the correct
    structure, and note that the historical `PATH` mechanism has always
    occupied the second tier.
  ],
  keywords: [code signing, trust caches, dynamic linking, content-addressed storage, operating system hardening],
)

= Introduction

A content-addressed store names an object by the digest of its contents and
places it at a path derived from that digest. For data this is unproblematic. For
programs it presumes something the store does not control: that the operating
system will execute a program from a location the store chose.

We report measurements showing that this presumption fails on a current hardened
operating system, in four distinct ways, and examine what a store must look like
as a result. The measurements arose during work on a command-line system that
stores its commands in a content-addressed object store, described separately;
the failures were encountered rather than sought, which we think strengthens
rather than weakens them as evidence about ordinary practice.

The limits are of two kinds. Two of them --- refusal to execute relocated
platform binaries, and refusal to execute static binaries --- are deliberate
security controls with published rationale @applesecurity. One --- the cost of a
first execution --- appears to be an artefact of enforcement rather than a
policy, and we were unable to establish its mechanism. One --- the
non-mappability of standalone executables --- is a consequence of the executable
format and predates any hardening @machodoc.

= Background

== Mach-O, dynamic linking and code signing

A Mach-O file declares its type in its header. `MH_EXECUTE` denotes a standalone
executable, which the kernel loads into a fresh process; `MH_DYLIB` denotes a
shared library, which the dynamic linker may map into an existing address space
@machodoc. An executable ordinarily carries `LC_LOAD_DYLINKER`, naming the
dynamic linker, and one or more `LC_LOAD_DYLIB` commands naming libraries to
bind.

Code signatures are embedded in the file and cover its pages. On Apple silicon
every executed binary must carry a valid signature. Signatures may be ad-hoc ---
self-referential, establishing integrity but not provenance --- or issued under
a developer identity. A distinct category, marked in the signature by a platform
identifier, denotes binaries shipped with the operating system, which are
additionally recorded in a kernel trust cache @applesecurity. The Apple Mobile
File Integrity subsystem enforces these policies at execution time.

== Content-addressed stores

Nix places build outputs at `/nix/store/<hash>-<name>` and never mutates them,
constructing user environments as trees of symbolic links into that store
@dolstra2006. The store is the canonical location: programs are built to be
executed from it, and the relocation question does not arise because nothing is
moved after the fact. A store that ingests existing system binaries, as ours
does, is in a different position, and it is that position we examine.

= Method

Measurements were taken on macOS 15.7.5, Apple silicon, with a warm page cache
except where cold behaviour is the quantity of interest. Timing arms fork,
redirect all three standard streams, execute the target, and wait. Each arm
executes its target once before timing and reports the arm as unavailable if the
execution itself failed, which distinguishes a genuinely fast program from a
path that does not exist.

Termination by signal is distinguished from a non-zero exit status. This
distinction is easy to lose: in a shell, the status of `cmd | head -1` is that
of `head`, and in Perl `$? >> 8` is zero for a signalled process. Both errors
masked the principal finding of §4.1 on first encounter.

Where a claim concerns a _class_ of binary, we report a matched pair drawn from
the same system, differing in the property under test.

= Findings

== Relocated platform binaries are terminated

Copying a system binary to another path and executing it produced no output and
a `SIGKILL`. The copy is byte-identical and carries the original embedded
signature; ad-hoc re-signing does not change the outcome.

#tbl(
  caption: [Matched pair. Both binaries are Apple-signed; they differ in whether the signature carries a platform identifier.],
  cols: (auto, auto, auto, auto),
  header: ([Binary], [Signature], [Original path], [Copy]),
  [`/usr/bin/uname`], [platform identifier 16], [exit 0, output correct], [`SIGKILL`, no output],
  [`git-core/git-add`], [Apple developer identity], [exit 0, output correct], [exit 0, output correct],
)

The determining property is the platform identifier, not the presence of a
signature, not the vendor, and not the file's permissions. The behaviour is
consistent with validation against the kernel trust cache, in which a binary is
recognised by identity and location and a copy is simply not the recognised
object. We did not attempt to establish the mechanism beyond this.

The extent matters for design. Surveying `/usr/bin`, `/usr/sbin` and the private
command directory of the installed version-control system, 991 of 1,157
executable commands fall into the relocatable-refused class; every one of them
lies under a system path.

== Statically linked executables are refused

The dynamic linker accounts for the greater part of program-load cost. An
obvious test is to remove it. The test cannot be performed.

#tbl(
  caption: [Two binaries containing the same instruction sequence: write a string, exit with status 7.],
  cols: (auto, auto, auto, auto),
  header: ([Binary], [Load commands], [Output], [Status]),
  [dynamically linked], [`LC_MAIN`, `LC_LOAD_DYLINKER`, `LC_LOAD_DYLIB`], [as expected], [7],
  [statically linked], [`LC_UNIXTHREAD`, no dylibs], [none], [`SIGKILL`],
)

The static binary was ad-hoc signed and re-signed; neither changed the result.
It is terminated before executing any instruction, which we established by
giving it an observable side effect --- a `write` system call --- that never
occurred.

The consequence is that the approximately 1.7 ms separating a bare `fork` from a
`fork` followed by a program load is not reducible on this platform. It is
frequently attributed to the kernel's `execve`; the correct attribution is to
mandatory dynamic linking, which is a platform policy. We note without measuring
it that the corresponding figure for a static binary on Linux would be expected
to be roughly two orders of magnitude smaller.

== First execution of a new inode

An inode that has never been executed costs 94--148 ms on its first execution and
1.65--2.13 ms subsequently, a factor of 48 to 76. The variance across rounds is
large and we do not attempt to narrow it.

#tbl(
  caption: [First and subsequent execution, 120 distinct copies per size, each executed once per pass.],
  cols: (auto, auto, auto, auto),
  header: ([Binary size], [First execution], [Second], [Ratio]),
  [49 KB], [115.43 ms], [2.13 ms], [54],
  [545 KB], [125.23 ms], [1.65 ms], [76],
  [4.2 MB], [119.96 ms], [1.85 ms], [65],
)

The cost is flat across a 128-fold range of sizes. This excludes hashing of the
binary's pages, which would scale with the quantity hashed, and is consistent
with a fixed-cost interaction with a system service. Newly created files carry a
`com.apple.provenance` extended attribute, which is a plausible trigger, but we
were not able to confirm a mechanism and do not claim one.

We attempted to pay the cost in advance without executing the program.

#tbl(
  caption: [Interventions applied to 20 freshly written copies before first execution. The unmodified control measured 148 ms in this round.],
  cols: (auto, auto, auto),
  header: ([Intervention], [Cost of intervention], [First execution after]),
  [`codesign -v` on each file], [5.72 ms], [99.38 ms],
  [remove the provenance attribute], [2.40 ms], [122.50 ms],
  [clear all attributes and re-sign ad-hoc], [14.12 ms], [128.95 ms],
  [execute the program once], [136.50 ms], [1.66 ms],
)

Only execution warms the inode. Given the round-to-round variance of the
control, the three unsuccessful interventions are not separable from one another
and we report only that none succeeded. The removal of the provenance attribute
additionally failed on its own terms: the attribute was present again on
inspection.

This interacts badly with content addressing specifically. Because an object's
path is derived from its contents, every newly ingested program is a new inode,
and the cost is incurred once per program. Executing a freshly installed program
in order to make it fast is not an acceptable installation step for software the
installer did not author, so the cost currently falls on the user's first use.

== Standalone executables cannot be mapped

Independent of any hardening, an `MH_EXECUTE` file cannot be mapped into a
running process and called into. It assumes ownership of the process: its own
stack, its own dynamic-linking session, and its own entry point. Only an
`MH_DYLIB` exporting a known symbol can be reached by a host that is already
running.

This is not a limit imposed by the operating system's security posture, and it
would apply equally on a permissive system. We include it because it partitions
programs along the same line as §4.1 does, for an unrelated reason, and the two
partitions coincide almost exactly in practice.

== Set-user-identity binaries are unreadable

Binaries such as `/usr/bin/sudo` cannot be read by an unprivileged process and
therefore cannot be hashed or ingested. This is unremarkable, but it must be
handled explicitly: an ingestion tool that treats a read failure as fatal will
abort partway through a directory and leave the store containing whatever it had
already written.

= Consequences for design

The four findings partition the set of programs a store may name into two
classes, and the partition is determined by a single question: did the store
build the program?

A program built for the store can be produced as a shared object with a known
entry point, can be placed at a content-derived path, and can be verified
against its digest. It is eligible for residency and for integrity.

A program the store merely names --- every system binary, every tool installed
by another mechanism --- can be neither. It cannot be mapped, because it is a
standalone executable. It usually cannot be relocated, because it is a platform
binary. It can only be referred to by absolute path, executed as a fresh
process, and taken on trust.

#tbl(
  caption: [The two tiers, and the intermediate case.],
  cols: (auto, auto, auto, auto),
  header: ([Class], [Storage], [Execution], [Integrity]),
  [built as a shared object], [content-addressed], [mapped into a host], [verified],
  [built as an executable], [content-addressed], [`execve`], [verified],
  [named, not built], [referred to by path], [`execve`], [none],
)

We consider this structure correct rather than regrettable. The historical
`PATH` mechanism is precisely the third row: a list of names for programs the
naming system does not own, cannot verify and did not build. A design that
treated the third row as an error condition would be unable to describe most of
an installed system. In our corpus it accounts for 991 of 1,157 commands.

The honest statement of the resulting limitation is that such a namespace cannot
authenticate the majority of what it names, and that the guarantee it offers is
therefore conditional on which tier a given command occupies. Presenting a
uniform integrity claim over a namespace of this composition would be false.

= Discussion

The security rationale for the first two findings is clear enough. Trust caches
allow the kernel to recognise system binaries cheaply and to refuse substituted
ones, and forbidding static executables ensures every process passes through a
linker that can enforce library-level policy. Both are defensible. Their effect
on software distribution mechanisms is nonetheless substantial and, in the
literature we are aware of, not much discussed: an entire family of designs that
work by placing binaries at computed paths is restricted to binaries the design
itself produced.

The third finding is the most awkward, because it has no stated rationale and no
mitigation we could find. A fixed penalty of roughly 100 ms on first execution is
invisible for software installed once and used for years, and highly visible for
a system that ingests programs continuously or fetches them on demand. It
penalises exactly the pattern that content addressing otherwise makes attractive.

We note a tension worth further work. Residency delivers a large improvement in
dispatch cost, reported separately, but is available only for the tier that is
also the smaller in practice. A system that wants both broad coverage and low
dispatch cost must either build more of what it names, which is the Nix
position, or accept a heterogeneous namespace in which the cost of a command
depends on its provenance.

= Limitations

All measurements come from one machine running one version of one operating
system on one processor architecture. We did not attempt the corresponding
measurements on Linux, where we expect §4.1 and §4.2 not to reproduce and §4.3
to be substantially smaller or absent; that comparison would materially
strengthen the paper and we regard its absence as the principal gap.

We did not establish mechanisms. The trust-cache explanation for §4.1 is
consistent with the evidence but not demonstrated, and the fixed-cost service
interaction proposed for §4.3 is a hypothesis supported only by the absence of
size dependence. Confirming either would require instrumentation we did not
have.

The directory survey counts executable regular files under three paths and
excludes anything unreadable or bearing a name outside a restricted character
set; it is a reasonable proxy for "commands available on this system" and not a
precise one.

= Conclusion

Content-addressed program storage rests on an assumption that a current hardened
operating system does not honour. Binaries marked as belonging to the platform
cannot be executed from a computed path; static binaries cannot be executed at
all, which places a floor of approximately 1.7 ms on program loading that no
user-space technique reaches; a newly created inode costs approximately 100 ms
on first execution regardless of its size, and we found no way to pay this in
advance; and standalone executables cannot be made resident in a host process
under any circumstances. The consequence is a namespace with two tiers, in which
verification and residency are available for programs the system builds and
neither is available for programs it names. Since the programs it names
constitute the overwhelming majority of an installed system, the correct posture
is to describe the guarantee per command rather than per namespace.

#bibliography("refs.bib", title: "References", style: "institute-of-electrical-and-electronics-engineers")
