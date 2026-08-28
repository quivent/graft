# Store

```
$GRAFT_HOME/                 default ~/.graft
  HEAD                       current commit hash, one line, the only mutable byte
  graft-full                 the cold-path implementation the fast path execs
  objects/<aa>/<rest>        every object, named by hash
```

Hashes are `b3:` followed by 64 lowercase hex characters (BLAKE3-256). The
object path shards on the first two hex characters so a store with thousands of
leaves is not one enormous directory.

Objects are immutable and written atomically: content goes to a temporary name
in the destination directory and is then renamed, so a reader never observes a
half-written object under its final hash. Writing an object that already exists
is a no-op, which is why grafting the same pack twice costs nothing and reports
the namespace unchanged.

Modes are `0444` for manifests and commits, `0555` for leaves.

**Not implemented:** garbage collection. Objects are never reclaimed, and a
failed `:add` leaves behind whatever it had already stored.
