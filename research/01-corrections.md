# Corrections

Claims made during development that the measurements later killed. Recorded
because the reasoning that produced them is the reasoning that produced the
rest.

### `/bin/true` is the process floor — **wrong**

It does not exist on macOS. The harness was timing a *failed* exec: fork and
exit, nothing loaded. Every comparison against that baseline was void. The same
error recurred twice more, on a wrong path to `nullexec` and on a static binary
the kernel refused. **Fix:** the harness now probes each command once and
refuses to time anything that fails to exec.

### Manifest I/O is below the noise floor, so mmap cannot win — **wrong twice**

The zero-I/O control came out *slower* than the arm doing five file reads,
which is proof of a noise-dominated harness rather than of free I/O. It also
does not follow that mmap loses; that needed its own measurement. When properly
measured in-process, I/O is 45.6 µs and mmap does lose — but for a reason the
first test never established.

### The mmap implementation was a strawman

`resolve_mmap` memcpy'd the mapping into a buffer anyway for two of six files,
paying mmap cost *plus* the copy, and called `munmap` every iteration — which a
one-shot CLI never needs to do.

### Assembly is kernel-bound — **wrong attribution**

`otool` showed the "no crt" binary carried `LC_LOAD_DYLINKER` and
`LC_LOAD_DYLIB(libSystem)`. dyld ran. It measured the same path as C and was
called "no runtime". The cost is **dyld**, which is merely unavoidable on macOS
rather than a kernel floor.

### graft carries 2.4 ms of its own startup — **wrong**

That was Rust runtime init plus image load, costs any Rust binary pays. graft's
own work is ~0.1 ms.

### Direct leaf exec costs 6.8 ms — **wrong**

The demo leaf was a `#!/bin/sh` script that exec'd `tr` — two interpreter
startups and a second program, none of it graft's. Every end-to-end figure
built on it was roughly double. **Fix:** verify with `file` that a leaf is a
native Mach-O before timing it.

### Cold-exec cost is flat with size — **measured nothing the first time**

A `python3 - || printf` guard silently succeeded, because python3 on this
machine exits 0 and emits nothing. The fallback never ran, no test binaries
were built, and all three arms exec'd nonexistent paths. The claim survived a
rebuilt test; the first run was measuring the fork floor.

### Breadth is free — **accidentally true**

Confirmed end to end, but node lookup is a linear scan and genuinely O(n). It
is invisible only because 2.8 µs hides under 2 ms of dyld.

### graft is faster than git — **wrong**

It is faster than `/usr/bin/git`, which is Apple's `libxcselect` shim. Against
the real git binary graft is 1.9 ms slower.

## Harness bugs worth remembering

- A probe that redirects stdout and stderr but **not stdin** hangs forever on
  any leaf that reads stdin. Cost two 2-minute timeouts.
- `$?` after a pipeline is the *last* command's status. `./binary | head -1`
  reports head's success and hides a SIGKILL.
- perl's `$?>>8` is 0 for a signal-killed process; the signal is in `$? & 127`.
  A "killed" guard written as `$r >= 128` never fires.
- `perl -pi -e` with an unescaped `$f` in the pattern interpolates an empty
  variable and can shred the file being edited.
- `[a-z]` in a shell `case` matches uppercase under the default collation. Set
  `LC_ALL=C`.
- `grep -c` prints `0` **and** exits 1 when nothing matches, so `|| echo 0`
  appends a second zero.
