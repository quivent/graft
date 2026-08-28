# Manifest — the node wire format

Tab-separated records, one per line, UTF-8. Chosen over JSON because a manifest
is read on every invocation and this parses with no allocator churn.

```
graft-manifest<TAB>1
desc<TAB><one line describing this node>
origin<TAB><where this subtree came from>
<kind><TAB><name><TAB><target><TAB><size><TAB>[<arg0><TAB>]<desc>
```

## Kinds

| Kind | `target` holds | Meaning |
|---|---|---|
| `node` | store hash | a child manifest; the walk descends into it |
| `leaf` | store hash | an executable in the store |
| `ref` | **absolute path** | an executable that must run from where it is |

`ref` exists because some binaries cannot be relocated — see
[06-constraints.md](06-constraints.md). A ref trades integrity for the ability
to name such a command at all, and help output marks it with `*` and prints
`reference` where a hash would be.

## Fields

- `name` — `[a-z0-9_-]`, at most 64 bytes. The restriction is what makes the
  `:` prefix on builtins collision-proof.
- `size` — bytes, `0` for nodes and refs.
- `arg0` — **optional**. Five fields means no `arg0` and `desc` is last; six
  means `arg0` sits at index 4 and `desc` is last. Old five-field manifests keep
  parsing.
- `desc` — free text, always the final field, so it may contain anything but a
  tab or newline.

## Canonical form

Children are sorted by name before rendering. An identical set of children must
hash identically or the merkle property does not hold.

## Why `arg0`

Multi-call binaries dispatch on `basename(argv[0])`. git's dashed commands are
exactly this: `git-var` and `git-status` are the same 7.6 MB binary, and it
decides what to do by the name it was invoked under. Without `arg0` in the
manifest, `graft git var` hands the binary `argv[0] = "var"`, git fails to
recognise itself and treats the next argument as the subcommand.

The compiler's default rule: **a leaf is invoked as its source file was named.**
`git-var` therefore gets `arg0 = git-var` with no annotation from the author.

## Size

At 500 commands a manifest is ~67 KB, or 133 bytes per command, dominated by
repeating the same 67-character hex hash in every record. A compiled form —
open-addressed hash table plus deduplicated raw 32-byte hashes — measures
14,224 bytes for the same 500 commands (28 B/cmd), fits in L1, and turns an
O(n) scan into a flat ~4.5 ns probe. **Specified, not implemented.**
