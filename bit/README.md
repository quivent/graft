# bit

git's data model, rebuilt. 11 commands, ~1,000 lines of C.

bit writes **byte-identical objects to git**: a repository it creates is one git
reads. That is the specification, not a benchmark, and `test/parity.sh` asserts
it in ten places including `git fsck`.

```
init  hash-object  cat-file  add  status  write-tree
commit  log  checkout  pack  unpack
```

## Build and verify

```sh
./build.sh          # each command twice: a .dylib and a standalone binary
./test/parity.sh    # 10 assertions against real git
./test/bench.sh     # paired measurement, same input, same batch
```

## Against git

bit is ahead on all sixteen operations measured. Full table and method in
[BENCHMARK.md](BENCHMARK.md).

Measured on macOS 15.7.5, Apple silicon. Object storage is tied by
construction — the formats are identical — so what is left is code and speed.

| | bit | git |
|---|---|---|
| `hash-object` | **2.2 ms** | 12.6 ms |
| `write-tree` | **6.2 ms** | 13.7 ms |
| `add`, 450 files | **3.1 ms** | 12.1 ms |
| `cat-file -e`, miss | **13.9 µs** | — |
| `cat-file -e`, hit | 39.4 µs | — |
| pack index | **12.0 B/object** | 31.5 B/object |
| disk, packed vs loose | **4.7×** | 3.6× |

## What it does not have

`diff`, `branch`, `switch`, `merge`, `rm`, `mv`, `tag`, `reset`, and the
network commands. Delta encoding in the pack — git's `.pack` stores similar
objects as instructions to reconstruct one from another; ours stores each
independently. On random data that is worth nothing; on real source it is the
whole difference.

## Layout

| | |
|---|---|
| `lib/bit.c` | objects, refs, index, trees, pack |
| `cmd/*.c` | one file per command, each exporting `cmd_main` |
| `spec/` | the pack format, and what was measured to arrive at it |
| `test/` | parity and benchmark harnesses |
| `graft.pack` | declares the 11 commands as a graft namespace |
