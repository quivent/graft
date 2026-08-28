# graft — overview

A CLI whose command tree is a merkle DAG of content-addressed objects.

Three ideas, in dependency order:

1. **A non-leaf node is data, not a program.** It is a *manifest*: a record
   listing its children by hash, each with the description shown in help. The
   dispatcher walks the whole depth in memory and performs exactly one `execve`,
   at the leaf. Depth costs no process hops.

2. **Every object is named by its BLAKE3 hash.** Manifests, commits and leaf
   binaries all live in one store. Identical content is one object, so 169 git
   commands that share 27 distinct binaries occupy 27 objects.

3. **Every change to the namespace is a commit.** Placing a child re-renders
   every manifest from the insertion point to the root, so the root hash names
   the entire namespace exactly. History, rollback and reproducibility are
   structural rather than features.

`HEAD` is the only mutable byte in the system.

## Files

| Spec | Covers |
|---|---|
| [01-store.md](01-store.md) | object store, hashing, layout |
| [02-manifest.md](02-manifest.md) | node wire format |
| [03-commit.md](03-commit.md) | history |
| [04-pack.md](04-pack.md) | what an author writes |
| [05-dispatch.md](05-dispatch.md) | argument parsing and handoff |
| [06-constraints.md](06-constraints.md) | what the platform refuses to allow |
| [07-building-commands.md](07-building-commands.md) | how to build a command interface this way |
| [../research/02-paper.md](../research/02-paper.md) | the architecture, and the measurements behind it |
