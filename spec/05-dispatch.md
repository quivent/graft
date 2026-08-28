# Dispatch

The parsing rule is deliberately rigid. A flexible one needs per-node flag
metadata, and that is the thing that sinks these designs.

1. The dispatcher owns exactly `--help` and `-h`, and **only while standing on
   a node**.
2. A token naming a child is consumed and the walk descends. The first token
   that does not name a child ends the walk.
3. Once a leaf or ref is reached, **every remaining token is forwarded
   verbatim**, `--help` included. The leaf owns its surface completely.

No metadata is required to parse arguments, and there is no ambiguity about who
owns a flag.

## Handoff

`execv`, never `fork` + `wait`. The dispatcher replaces its own process image,
so a dispatched command is one process running two programs in sequence.
Signals, exit codes, the tty and stdin pass through with nothing to plumb, and
no supervising process sits on the stack.

`argv[0]` is the entry's `arg0` when set, otherwise the name as typed.

## Builtins

Builtins live behind a `:` prefix — `:add`, `:log`, `:which`. Since names are
`[a-z0-9_-]`, a builtin can never collide with something you graft. Reserving
real words like `add` would make your namespace's vocabulary hostage to the
tool's.

## Split implementation

| Path | Binary | Handles |
|---|---|---|
| hot | `graftd` (C, 34 KB) | resolve and `execve` |
| cold | `graft-full` (Rust) | `:` builtins, pack compilation, hashing, help rendering |

The fast path execs the cold path for anything it does not own. C over Rust
buys ~0.7 ms of avoided runtime init on a path where the total is ~2 ms.
