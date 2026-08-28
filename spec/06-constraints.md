# Platform constraints

Things the operating system refuses to allow, discovered by measurement.

## macOS platform binaries cannot be relocated

A binary carrying `Platform identifier` in its code signature is validated by
AMFI against the kernel trust cache. Copy it to another path and the kernel
**SIGKILLs it** — no output, exit 137, before a single instruction runs.

```
/usr/bin/uname            rc=0    Darwin arm64      Platform identifier=16
/tmp/uname-copy           rc=137  (nothing)         relocated copy
```

Ordinary Apple-signed binaries are fine. Xcode's `git-core/git-add` has no
platform identifier and relocates without complaint.

**Consequence:** a content-addressed store cannot hold `/bin`, `/sbin`,
`/usr/bin`, `/usr/sbin` or `/usr/libexec`. Those become `ref` records — named by
absolute path, integrity unverifiable. In the corpus, 991 of 1157 commands are
refs for this reason.

## Static binaries do not run

macOS refuses static executables on arm64. A hand-written `LC_UNIXTHREAD`
binary with no `LC_LOAD_DYLINKER` is killed at exec even after ad-hoc signing:
it printed nothing and returned 137, while an otherwise identical dyld-linked
version printed and returned 7.

**Consequence:** dyld is mandatory, and the ~1.3 ms it costs is not avoidable
on this platform by any means available in userspace. It is a platform
decision, not a kernel or hardware floor. On Linux a static binary runs and the
same work costs roughly 0.05 ms.

## First execution of a new inode costs ~95 ms

Any never-before-executed inode pays a fixed ~95–148 ms on first exec, **flat
across a 128x range of binary sizes** (49 KB, 545 KB, 4.2 MB all cost the
same). Flat cost rules out signature hashing, which would scale with pages
hashed, and points at a round trip to a system security daemon.

Because the store is content-addressed, every newly grafted leaf is a brand-new
inode and pays this once. Only an actual execution warms it — `codesign -v`,
clearing xattrs and re-signing ad-hoc all failed to.

**Unresolved.** Executing a freshly installed leaf to make it fast is not an
acceptable install step, and lazy fetch would make this worse rather than
better.

## Setuid binaries are unreadable

`/usr/bin/sudo` and friends cannot be read, so they cannot be hashed or stored.
The pack generator skips anything failing `-r`.
