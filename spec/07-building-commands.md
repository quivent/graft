# Building a command interface

How to construct a CLI where every actionable command is a binary, and the
tree that routes to them is data.

## 1. Decide the tier for each command

| You want | Kind | Dispatch | Requirement |
|---|---|---|---|
| speed, and you build the command | `obj` | map once, jump — **108 ns** | position-independent object exporting `cmd_main` |
| isolation, or the command is a normal program you build | `leaf` | `execve` — **1.64 ms** | any executable; copied into the store |
| to name a program you do not own | `ref` | `execve` — **1.64 ms** | nothing; left where it is, unverifiable |

Default to `leaf`. Promote to `obj` only for commands you own and dispatch often
enough to clear the ~223-dispatch breakeven. Use `ref` when you must — every
system binary is one, because macOS platform binaries are SIGKILLed on
relocation and a standalone executable cannot be mapped into a foreign address
space anyway.

## 2. Write the command

The ABI is one exported symbol:

```c
int cmd_main(int argc, char **argv);
```

`argv[0]` is the command's own name, exactly as an executable would receive it,
so the same source builds both ways — add a `main` that forwards to `cmd_main`
and you have a `leaf` instead.

A command that only prints a list is still a command:

```c
#include <stdio.h>
int cmd_main(int argc, char **argv) {
    (void)argc; (void)argv;
    static const char *animals[] = { "dog", "cat" };
    for (unsigned i = 0; i < sizeof animals / sizeof *animals; i++)
        printf("%s\n", animals[i]);
    return 0;
}
```

Constraints that come with sharing an address space: no `exit()` (it takes the
host down — return instead), no assumption of a fresh heap or a clean global
state between calls, and no reliance on the process dying to clean up. A crash
is not contained. If any of that is unacceptable for a given command, it should
be a `leaf`.

## 3. Build it

```sh
corpus/mkobj.sh src/dog.c build/dog.dylib
```

which is `cc -O2 -fPIC -dynamiclib` on macOS, `-shared` elsewhere, and then
verifies the object actually exports `cmd_main` rather than shipping something
the host cannot dispatch to.

## 4. Declare the tree

A pack is the source form. Authors name files; they never compute a hash.

```
graft-pack	1
desc	Feed the animals
origin	demo/feed@v1
node	animal	animal.pack	Feed a specific animal
obj	list	build/list.dylib	List the animals you can feed
```

```
graft-pack	1
desc	Feed a specific animal
obj	dog	build/dog.dylib	Feed dogs
obj	cat	build/cat.dylib	Feed cats
```

Descriptions are captured here, at compile time. That is why `--help` at a node
is one file read and never runs a child to ask what it does.

## 5. Graft and index

```sh
graft :add demo/feedpack --at feed
graft :index
```

`:add` hashes every object, stores it, rewrites every manifest from the
insertion point to the root, and commits. `:index` compiles the whole namespace
into one open-addressed table keyed on the full command path, so a resident host
resolves any command in a single probe.

## 6. Run it

Under the resident host, which maps and jumps:

```sh
$ printf 'feed animal dog --count=2 --days=3 --quantity=2\nfeed list\n' | graft :run
fed 2 dogs 2 units/day for 3 days = 12 total
dog
cat
  2 jumped, 0 exec'd, 0 unresolved
```

Under the one-shot host, `leaf` and `ref` commands work normally and an `obj`
reports that it needs a host:

```sh
$ graft feed animal dog
graft: that command is a mappable object, not an executable.
  run it under a resident host:  graft :run
```

## 7. Where the host comes from

Something has to stay alive for mapping to pay off. In descending order of how
much it buys you:

- **A shell integration** — the namespace resolved inside the interactive
  shell, so every command the user types is a jump.
- **A script or batch runner** — `graft :run` fed by a pipeline, which is what
  the benchmark above measures.
- **A REPL** for the tool itself.
- **A daemon**, if commands must be reachable from unrelated processes; note
  that the IPC to reach it costs more than the exec you were avoiding, so this
  is usually the wrong answer.

A genuinely one-shot invocation amortises nothing, and should use `leaf`.

## 8. Checklist

- [ ] Commands that are hot and yours are `obj`; everything else is `leaf` or `ref`
- [ ] Every `obj` exports `cmd_main` and never calls `exit()`
- [ ] Descriptions are in the pack, not discovered at runtime
- [ ] `:index` is regenerated after every mutation (`:add` does this)
- [ ] A host exists, and the workload clears ~223 dispatches
