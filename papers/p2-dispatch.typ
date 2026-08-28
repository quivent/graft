#import "tmpl.typ": paper, tbl

#show: paper.with(
  title: "The Cost of Dispatch in Command-Line Interfaces: An Optimisation Ceiling, and What Lies Above It",
  authors: (
    (name: "Dean", affiliation: "Eigen", email: "dean@eigen.codes"),
  ),
  abstract: [
    Command-line tools are conventionally executed one process per invocation.
    We measure where the time in such an invocation is spent and find that
    routing --- deciding which code should run --- accounts for approximately
    1.2% of it, while loading the program accounts for essentially all of the
    remainder. This places a ceiling on every optimisation applied to the
    routing structure. We demonstrate the ceiling directly by constructing an
    open-addressed index that resolves a command in a single probe rather than a
    six-file traversal: the index is 1,125 times faster at the component it
    replaces and produces no measurable end-to-end change. We further show, in a
    controlled experiment varying only the number of registered subcommands from
    10 to 2,000 in an otherwise identical binary, that conventional frameworks
    do not pay a meaningful cost for breadth either, so structural improvements
    to routing are parity rather than advantage. Removing process creation
    instead, by mapping programs into a resident host and dispatching through a
    2,048-byte address table, reduces per-command cost from 1,825,188 ns to
    108.5 ns, a factor of 16,817, with a break-even point of 223 dispatches. We
    also report the harness defects that invalidated four earlier rounds of this
    measurement, each of which produced a plausible number from a code path that
    never ran.
  ],
  keywords: [program loading, dynamic linking, dispatch, benchmarking methodology, command-line interfaces],
)

= Introduction

The question this paper addresses is narrow: when a user types a command and a
tool runs it, where does the time go? The question is worth asking carefully
because the intuitive answer is wrong in a way that misdirects optimisation
effort. Routing --- the work of mapping a typed name to the code that implements
it --- is where a designer's attention naturally falls, because it is the part
the designer controls. It is not where the time is.

We report measurements taken during the construction of a command-line system in
which the command tree is stored externally as content-addressed data, described
separately. That design provided a convenient testbed because it makes the
routing structure explicit and independently replaceable, so the effect of
improving it can be isolated.

Section 2 describes the harness and, at some length, the defects we had to
eliminate from it; we consider this material to be a result rather than
housekeeping, because each defect produced a plausible measurement from a code
path that was not executed. Sections 3 to 5 establish the cost of program
loading, the cost of routing, and the cost of breadth. Section 6 measures
dispatch when program loading is removed.

= Methodology

== Harness

Each timed arm forks a child, redirects its standard input, output and error to
`/dev/null`, and executes the command under test; the parent waits. Timing uses
`clock_gettime(CLOCK_MONOTONIC)` or an equivalent high-resolution clock.
Repetition counts are 300 for arms costing milliseconds and up to $2 times 10^6$
for arms costing nanoseconds.

Two properties of the harness are load-bearing and were absent from earlier
versions.

First, every arm executes its command once before timing begins and inspects the
result. If the child exits with the sentinel status indicating that `exec`
itself failed, the arm is reported as unavailable rather than timed. Without
this check, a mistyped or non-existent path yields a fast, stable and entirely
meaningless number: the cost of forking and exiting.

Second, the probe redirects standard input as well as standard output and
standard error. A command that reads standard input to end-of-file will
otherwise inherit the terminal and block indefinitely.

== Warming

The first execution of an inode that has never been executed costs approximately
95 ms on this platform, against 1.7--2.4 ms warm. Every binary under test is
therefore executed once, uncounted, before timing. An unwarmed measurement of
the resident host reported 143 ms per program mapping and 113 ms per process
creation, both of which are the cold-inode penalty rather than the quantity
intended.

== Defects eliminated

We record these because each produced a credible number.

*Timing a failed execution.* `/bin/true` does not exist on macOS. Timing it
measures fork and exit, 0.63 ms, which was reported as a process-creation floor
and used as a baseline for subsequent comparisons. The same class of error
recurred twice: once with an incorrect path to a control binary, and once with a
statically linked binary that the kernel refuses to execute.

*Reporting a silent fallback.* An open-addressed index encoded string offsets
relative to the start of its string region, while the reader computed them
relative to the start of the file. Every lookup missed, the reader fell back to
the traversal it was meant to replace, and the resulting measurement --- "the
index makes no difference" --- was a comparison of the traversal with itself.
The conclusion happened to survive a corrected measurement, which is not the
same as having been established by the first one.

*Pipeline exit status.* In a shell, `$?` after `cmd | head -1` is the status of
`head`. A binary terminated by `SIGKILL` in such a pipeline reports success. In
Perl, `$? >> 8` is zero for a signalled process, so a guard written as
`$r >= 128` never fires.

*Unrepresentative workload.* An early control was a shell script that executed
another program, so the arm measured two interpreter start-ups and two program
loads rather than one. Every figure derived from it was approximately double.
Arms now verify with `file` that the target is a native executable of the
expected type.

= The cost of loading a program

#tbl(
  caption: [Single invocation, 300 runs, warm. macOS 15.7.5, Apple silicon.],
  cols: (auto, auto, auto),
  header: ([Arm], [What it exercises], [Cost]),
  [`fork` + `exit`], [no program image loaded], [0.63 ms],
  [assembly, no C runtime], [dynamic linker still present], [2.25 ms],
  [C, empty `main`], [C runtime, dynamic linker, system library], [2.37 ms],
  [Rust, empty `main`], [the above and language runtime initialisation], [3.33 ms],
  [static assembly, no dynamic linker], [refused by the kernel], [---],
)

Approximately 1.7 ms separates forking a process from forking a process and
loading a program into it. Two observations constrain the interpretation.

Hand-written assembly does not improve on C. An earlier version of this
measurement described the assembly arm as free of any runtime. Inspection of the
resulting binary with `otool` showed load commands `LC_LOAD_DYLINKER` and
`LC_LOAD_DYLIB(libSystem)`: the dynamic linker ran, and the arm measured the
same path as the C arm. The 0.12 ms difference between them is within run-to-run
variation.

The cost is therefore attributable to dynamic linking rather than to language
runtime or to the kernel's `execve` proper. This is testable by removing the
dynamic linker, and the test fails in an informative way: a binary built with
`LC_UNIXTHREAD` and no dynamic library dependencies, ad-hoc signed, produced no
output and terminated with `SIGKILL`, while a byte-equivalent dynamically linked
version printed its message and returned its exit code. The platform does not
permit the experiment. We conclude that the floor is a platform decision rather
than a hardware or kernel limit, and note that a static binary on Linux would be
expected to cost on the order of 0.05 ms.

Rust costs approximately 0.7 ms more than C at start-up, which is why the
implementation described in the companion paper places its resolution path in C
and its mutation path in Rust.

= The cost of routing

One complete resolution in the system under test reads a head pointer, a commit
object and four manifests: six files. Measured in-process over $2 times 10^5$
iterations with a warm page cache:

#tbl(
  caption: [One complete namespace resolution, measured without process creation.],
  cols: (auto, auto, auto),
  header: ([Method], [System calls per file], [Cost]),
  [`read()`, six separate files], [open, read, close], [42.50 µs],
  [`mmap()`, six separate files], [open, fstat, mmap, munmap, close, and a fault], [55.72 µs],
  [`read()`, one packed file], [open, read, close], [6.25 µs],
)

Memory mapping is 31% slower for objects of this size. Per file it requires five
system calls and a page fault against three system calls and a copy of roughly
500 bytes; a fault costs 1--2 µs where the copy costs tens of nanoseconds. We
note that the result is specific to the object being mapped and does not
generalise, a point we return to in §6.

Resolution is thus 42.5 µs of a 3,400 µs invocation: 1.2%.

Within a node, name lookup was originally a linear scan over tab-separated text.
We compared it with an open-addressed table with deduplicated raw digests.

#tbl(
  caption: [Locating one command among 500, $3 times 10^5$ iterations.],
  cols: (auto, auto, auto, auto),
  header: ([Query], [Linear scan], [Hash probe], [Ratio]),
  [first record], [20.9 ns], [5.6 ns], [3.7],
  [middle record], [2,798.7 ns], [4.6 ns], [611],
  [last record], [5,085.2 ns], [4.5 ns], [1,125],
)

The compiled form is also 4.7 times smaller --- 14,224 against 66,936 bytes ---
because the text form repeats an identical 67-character digest in every record.
At 14 KB the structure fits in a first-level data cache, and the probe is flat
with respect to position while the scan is linear in it.

We then built the corresponding whole-namespace index, in which any command
resolves in a single probe of a single file rather than a traversal. End to end,
with the index: 2.47 ms. Without it: 2.50 ms.

This is the central negative result. A 1,125-fold improvement at the component,
and a 6.8-fold improvement in the file access it replaces, produce no measurable
change, because the component was 1.2% of the whole. Any optimisation applied
inside the process model is bounded by the same figure.

= Does breadth cost anything?

If conventional frameworks paid a cost proportional to the number of
subcommands, flat scaling would be an advantage rather than parity. We tested
this directly. A single Go program constructs one command object per subcommand
during initialisation --- name, short description, long description and four
flags, which is what Cobra, clap, click and argparse each do in some form ---
and then dispatches. Only the count varies.

#tbl(
  caption: [Identical binary, same batch, 300 runs; only the subcommand count differs.],
  cols: (auto, auto),
  header: ([Subcommands constructed at start-up], [Cost]),
  [10], [3.02 ms],
  [100], [3.55 ms],
  [500], [3.16 ms],
  [2,000], [3.77 ms],
  [external namespace, 4 commands, same batch], [3.79 ms],
  [external namespace, 500 commands, same batch], [3.59 ms],
)

Constructing 2,000 command objects costs approximately 0.75 ms more than
constructing 10, and the series is not monotonic: 500 is faster than 100, which
is within the noise of this arm. Breadth is close to free for the incumbent
design as well.

The external namespace is not faster than the equivalent Go binary in the same
batch. We emphasise that cross-batch comparison is unsafe here: the same
namespace arm measured 2.52 ms in one batch and 3.79 ms in another, so only rows
gathered together may be compared.

= Dispatch without loading a program

The preceding sections bound what can be gained inside the process model. This
section leaves it.

If a program's code is already present in the address space of a running host,
dispatching to it is an indexed lookup followed by a call rather than a process
creation. We constructed 256 commands twice --- once as standalone executables,
once as position-independent shared objects exporting a single entry point ---
and measured both.

#tbl(
  caption: [256 commands, four dispatch models. All inodes warmed before timing.],
  cols: (auto, auto),
  header: ([Model], [Cost per dispatch]),
  [table probe and call, code mapped], [84.74 ns],
  [direct call, no lookup (floor)], [13.87 ns],
  [fork and execute a standalone binary], [1,640,952 ns],
)

The routing table for 256 entries occupies 2,048 bytes, which is a single page
and fits comfortably in a first-level data cache. Routing costs 71 ns above the
floor; the remaining 1.64 ms in the third arm is the operating system loading a
program.

We then implemented the model in the system itself rather than in a harness. The
host reads the compiled index once, resolves a command in one probe, and for a
mappable command maps the object on first use and thereafter reaches it through
an address recorded in the table entry.

#tbl(
  caption: [Resident host, $10^6$ dispatches over 256 commands.],
  cols: (auto, auto, auto),
  header: ([Quantity], [Value], [Note]),
  [mapping 256 programs], [407.7 ms], [once],
  [steady-state dispatch], [108.5 ns], [line parsing, probe, call],
  [fork and execute, same commands], [1,825,188 ns], [one-shot model],
  [ratio], [16,817], [---],
  [break-even], [223 dispatches], [---],
)

The 24 ns between the harness figure and the implementation figure is input line
parsing, which the harness did not perform.

Two implementation defects are worth recording. The address cache was first
keyed by file path and searched linearly, which cost approximately 14 µs per
dispatch at 256 commands --- two orders of magnitude more than the call it
guarded. Recording the resolved address in the index slot at which the command
was found removes the search entirely. Separately, a mappable object cannot be
executed by the one-shot model at all, because there is no address space to map
it into; this must be reported as a distinct condition rather than surfacing as
an obscure execution failure.

= Discussion

The results support a single structural conclusion. In the one-process-per-
invocation model, the cost of a command is the cost of loading a program, and
every remaining component is small enough that improving it is not observable.
The routing structure is therefore the wrong place to spend effort if the goal is
latency, however large the improvements to it appear in isolation.

The alternative is not free. A resident host places every command in one address
space, so a fault in any command terminates the host; process isolation is
precisely what the 1.64 ms purchases. Commands must be position-independent
objects exporting a known symbol rather than arbitrary executables, which
narrows the set of languages that can supply them and forbids ordinary process
exit. And something must remain alive for the mapping to be amortised: an
interactive shell, a batch runner or a language-level interpreter. A genuinely
single invocation amortises nothing and should use the process model.

The break-even figure of 223 dispatches is the relevant decision variable, and
lazy mapping --- mapping a program on first use rather than at start-up --- would
remove the fixed cost, leaving approximately 1 ms for the first use of each
command and 108 ns thereafter.

Finally, we note that the earlier finding that memory mapping loses to `read()`
is correct for manifests and misleading as a general statement. Applied to the
programs rather than to the metadata, mapping is the mechanism that produces the
entire result in §6. The object being mapped determines the answer.

= Threats to validity

All measurements are from one machine, one operating system version and one
processor architecture, and the dynamic-linking floor in §3 is specific to a
platform that forbids static executables. Run-to-run variation between batches
reached approximately 0.3 ms for millisecond-scale arms, which exceeds several
of the differences we report; we have therefore restricted comparisons to arms
gathered in a single batch and have declined to attribute differences smaller
than that. The 256 synthetic commands perform negligible work, which maximises
the visibility of dispatch overhead and correspondingly overstates its share for
any realistic command. The resident-host figure excludes the cost of whatever
mechanism supplies command lines to the host, which in an interactive setting is
likely to dominate.

= Conclusion

Routing accounts for approximately 1.2% of the cost of executing a command-line
tool under the conventional execution model, and we demonstrate the resulting
ceiling by building an index that is 1,125 times faster at its component and
produces no measurable end-to-end change. Conventional frameworks pay little for
breadth either, so improvements to routing structure are parity rather than
advantage. The available factor lies in not loading a program at all: mapping
commands into a resident host and dispatching through a small address table
reduces per-command cost by a factor of 16,817, at the cost of process
isolation, an interface constraint on commands, and the requirement that a host
persist across at least 223 invocations.

#bibliography("refs.bib", title: "References", style: "institute-of-electrical-and-electronics-engineers")
