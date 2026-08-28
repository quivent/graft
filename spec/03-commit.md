# Commit

```
graft-commit<TAB>1
root<TAB><manifest hash>
parent<TAB><commit hash>        omitted for the first commit
time<TAB><unix seconds>
note<TAB><what changed>
```

`HEAD` names a commit; the commit names a root manifest. History is the parent
chain, so there is no separate log file to fall out of sync with the objects.

Every namespace mutation goes through a commit, including `:desc`.

`:rollback` is **append-only**: it commits the older root forward with the
current HEAD as parent, rather than moving HEAD backwards. Nothing is orphaned
and the fact that a rollback happened stays in the history.
