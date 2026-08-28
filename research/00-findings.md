# Findings

macOS 15.7.5, Apple silicon, warm page cache unless stated. Every arm probes
its command once and refuses to time anything that fails to exec.

## The floor nobody reaches

| | |
|---|---|
| `fork` + `exit`, no image loaded | 0.63 ms |
| asm, no crt, **but still dyld-linked** | 2.25 ms |
| C `main(){return 0;}` | 2.37 ms |
| Rust hello-world | 3.33 ms |
| static asm, no dyld | **refuses to run — SIGKILL** |

Writing the dispatcher in assembly buys nothing, because the cost is not the
runtime you skip — it is loading a Mach-O through dyld, and dyld is mandatory
on macOS. C over Rust buys ~0.7 ms of runtime init, which is why the hot path
is C.

## What graft costs

| | |
|---|---|
| leaf alone, no dispatcher | 2.43 ms |
| `nullexec` → leaf (2 images, zero file I/O) | 4.59 ms |
| `graftd` → leaf (2 images, 6 files read) | 4.28 ms |
| `graft` → leaf (Rust) | 5.02 ms |

The tax is one extra program image, ~1.9 ms. `nullexec` isolates it: it does
nothing but `execve` its argument. Note it lands *above* `graftd`, which does
strictly more work — the file-I/O difference is smaller than the ~0.3 ms
run-to-run noise, so I/O must be measured in-process, not end to end.

## Reading the tree

In-process, 200,000 iterations. One resolution is `HEAD` → commit → four
manifests, six files.

| | |
|---|---|
| `read()` — 6 separate files | 45.60 µs |
| `mmap()` — 6 separate files | 60.91 µs |
| `read()` — 1 packed file | 7.34 µs |

mmap loses. Per file it is open + fstat + mmap + munmap + close plus a page
fault, against open + read + close plus a ~500-byte memcpy; a fault is 1–2 µs,
the memcpy ~30 ns. The structural win is packing six objects into one: 6.2x —
but 38 µs of a 4,280 µs command is ~1%.

## Node lookup is O(n) and shouldn't be

Linear `strncmp` scan over a 500-record text manifest, versus an open-addressed
hash table with deduplicated raw 32-byte hashes:

| lookup | linear scan | hash probe | |
|---|---|---|---|
| `cmd-001` | 20.9 ns | 5.6 ns | 3.7x |
| `cmd-250` | 2,798.7 ns | 4.6 ns | 611x |
| `cmd-500` | 5,085.2 ns | 4.5 ns | 1125x |

Size drops 66,936 → 14,224 bytes (133 → 28 B/cmd) because 500 records each
carried the *same* 67-character hex hash. At 14 KB the node is L1-resident and
the probe is flat regardless of position.

"Breadth is free" was only accidentally true: 2.8 µs of scanning is invisible
under 2 ms of dyld. The structure is O(n) and unfixed.

## Command count costs conventional CLIs nothing either

One Go binary, modelling what cobra/clap/click/argparse do — construct a
command object per subcommand before dispatching — with only N varying:

| commands registered | |
|---|---|
| 10 | 3.02 ms |
| 100 | 3.55 ms |
| 500 | 3.16 ms |
| 2000 | 3.77 ms |
| *graft, 4 commands, same batch* | 3.79 ms |
| *graft, 500 commands, same batch* | 3.59 ms |

Not monotonic. Flat scaling is **parity with the incumbent, not an advantage**,
and graft is not faster than an equivalent Go binary. There is no performance
story here.

## The corpus

1157 commands mapped from git, `/usr/bin` and `/usr/sbin`, built in 2.8 s.

| | |
|---|---|
| git commands, stored as leaves | 166 → **27 distinct objects** |
| `/usr/bin`, referenced | 786 |
| `/usr/sbin`, referenced | 205 |
| objects on disk | 35 |

140 of git's 169 dashed binaries are byte-identical; content-addressing
collapses them without being asked.

| | |
|---|---|
| `/usr/bin/uname` direct | 1.64 ms |
| `graft sys uname` (ref, 786 siblings) | 2.81 ms |
| real git binary direct | 4.12 ms |
| `graft git version` (leaf, 166 siblings) | 6.02 ms |
| `/usr/bin/git version` (**Apple shim**) | 10.38 ms |

`graft git version` beats `/usr/bin/git` by 1.7x — not through architecture,
but because `/usr/bin/git` links `libxcselect.dylib` and is Apple's shim.
graft points at the real binary and skips it. Against the real binary, graft is
1.9 ms *slower*, exactly the image-load tax.

## Help

| | |
|---|---|
| `graft --help` (3 children) | 3.20 ms |
| `graft git --help` (166 children) | 3.36 ms |
| `graft sys --help` (786 children) | 3.74 ms |
| `git help -a` (native, 169) | 12.27 ms |

262x more children costs 0.54 ms. This is the one speed claim that holds, and
it is narrow: help at a node is one file read because descriptions were
captured at install time, where Docker's plugin model execs every child to ask.

## What actually justifies the design

Not speed.

- **Deduplication.** 1157 commands, 35 objects. 169 git commands, 27 objects.
- **Lazy distribution.** Ship a 67 KB manifest, fetch leaves on demand.
- **Independently versioned, polyglot subtrees.**
- **Merkle history** — rollback, determinism, reproducible namespaces, structural.
- **One extension mechanism** for built-ins and third parties alike.
