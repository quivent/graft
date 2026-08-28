//! Compiling a *pack* (what an author writes) into *manifests* (what the
//! dispatcher reads).
//!
//! An author names files; they never compute a hash. The compile step resolves
//! every path to content and stamps the descriptions in. This is why `--help`
//! costs one manifest read and never execs a child to ask what it does — the
//! description was captured at graft time, not at call time.

use crate::manifest::{valid_name, Entry, Kind, Manifest};
use crate::store::Store;
use std::path::Path;

const MAGIC: &str = "graft-pack";
const VERSION: &str = "1";

pub struct Compiled {
    pub hash: String,
    pub desc: String,
    pub leaves: usize,
}

pub fn compile(store: &Store, pack: &Path) -> Result<Compiled, String> {
    let pack = if pack.is_dir() { pack.join("graft.pack") } else { pack.to_path_buf() };
    let dir = pack.parent().unwrap_or(Path::new(".")).to_path_buf();
    let text = std::fs::read_to_string(&pack)
        .map_err(|e| format!("{}: {e}", pack.display()))?;
    let at = |n: usize| format!("{}:{}", pack.display(), n + 1);

    let mut lines = text.lines().enumerate();
    match lines.next().map(|(_, l)| l.split('\t').collect::<Vec<_>>()) {
        Some(ref h) if h.len() == 2 && h[0] == MAGIC && h[1] == VERSION => {}
        _ => return Err(format!("{}: not a {MAGIC} v{VERSION} (fields are tab-separated)", pack.display())),
    }

    let mut m = Manifest::default();
    let mut leaves = 0usize;
    for (n, line) in lines {
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let f: Vec<&str> = line.split('\t').collect();
        match f[0] {
            "desc" if f.len() == 2 => m.desc = f[1].to_string(),
            "origin" if f.len() == 2 => m.origin = f[1].to_string(),
            "leaf" | "node" | "ref" | "obj" if f.len() == 4 || f.len() == 5 => {
                let (name, src) = (f[1], f[2]);
                let (arg0, desc) = if f.len() == 5 { (f[3], f[4]) } else { ("", f[3]) };
                if !valid_name(name) {
                    return Err(format!("{}: `{name}` is not a valid name (a-z 0-9 - _)", at(n)));
                }
                let target = dir.join(src);
                if f[0] == "ref" {
                    // not stored: recorded as an absolute path, because this binary
                    // cannot survive being relocated (macOS platform binaries)
                    // Absolutise, but do NOT resolve symlinks. A multi-call
                    // binary is reached through a symlink whose *name* selects
                    // its behaviour: git-core/git-add links to bin/git, and
                    // canonicalising it collapses 169 distinct commands onto
                    // one path and loses every argv[0].
                    if !target.exists() {
                        return Err(format!("{}: {}: no such file", at(n), target.display()));
                    }
                    let abs = if target.is_absolute() {
                        target.clone()
                    } else {
                        std::env::current_dir()
                            .map_err(|e| format!("{}: {e}", at(n)))?
                            .join(&target)
                    };
                    let base = abs.file_name().and_then(|s| s.to_str()).unwrap_or(name);
                    let arg0 = if !arg0.is_empty() { arg0.to_string() }
                               else if base != name { base.to_string() } else { String::new() };
                    m.put(Entry {
                        kind: Kind::Ref,
                        name: name.into(),
                        hash: abs.to_string_lossy().into_owned(),
                        arg0,
                        desc: desc.into(),
                    });
                } else if f[0] == "leaf" || f[0] == "obj" {
                    let bytes = std::fs::read(&target)
                        .map_err(|e| format!("{}: {}: {e}", at(n), target.display()))?;
                    let hash = store.put(&bytes, true).map_err(|e| format!("{}: {e}", at(n)))?;
                    leaves += 1;
                    // default: call it whatever its file was called
                    let base = target.file_name().and_then(|s| s.to_str()).unwrap_or(name);
                    let arg0 = if !arg0.is_empty() { arg0.to_string() }
                               else if base != name { base.to_string() }
                               else { String::new() };
                    let kind = if f[0] == "obj" { Kind::Obj } else { Kind::Leaf };
                    m.put(Entry { kind, name: name.into(), hash, arg0, desc: desc.into() });
                } else {
                    let sub = compile(store, &target)?;
                    leaves += sub.leaves;
                    let desc = if desc.is_empty() { sub.desc } else { desc.to_string() };
                    m.put(Entry { kind: Kind::Node, name: name.into(), hash: sub.hash, arg0: String::new(), desc });
                }
            }
            "desc" | "origin" => return Err(format!("{}: `{}` wants 2 fields", at(n), f[0])),
            "leaf" | "node" | "ref" | "obj" => return Err(format!("{}: `{}` wants 4 or 5 fields", at(n), f[0])),
            other => return Err(format!("{}: unknown record `{other}`", at(n))),
        }
    }

    let hash = store.put(&m.render(), false).map_err(|e| e.to_string())?;
    Ok(Compiled { hash, desc: m.desc, leaves })
}
