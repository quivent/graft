# Pack — what an author writes

The pack is the source form; manifests are the compiled form. Authors name
files, never hashes.

```
graft-pack<TAB>1
desc<TAB>Text munging
origin<TAB>jay/textpack@v1
leaf<TAB>count<TAB>bin/count<TAB>Lines, words and bytes
leaf<TAB>var<TAB>/path/git-var<TAB>git-var<TAB>Show a git variable
ref<TAB>uname<TAB>/usr/bin/uname<TAB>Print system information
node<TAB>case<TAB>case/graft.pack<TAB>Upper and lower casing
```

Paths are relative to the pack file. Four fields means no `arg0`; five means
`arg0` sits at index 3 and `desc` is last.

Compiling resolves every path to content, hashes it, stores it, and stamps the
descriptions into the manifest. **This is why `--help` at a node costs one file
read and never execs a child to ask what it does** — the description was
captured at install time. Docker's CLI-plugin model does the opposite, exec'ing
every plugin with `docker-cli-plugin-metadata` at help time.

`node` records recurse into another pack file, so a pack tree compiles to a
manifest tree in one pass.

Lines beginning with `#` are comments.
