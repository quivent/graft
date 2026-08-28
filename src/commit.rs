//! History. A commit names a root manifest and its parent commit, so the whole
//! namespace — every node, every leaf, and every state it has ever been in — is
//! one merkle DAG. HEAD is the only mutable byte in the system.

use crate::store::Store;

const MAGIC: &str = "graft-commit";
const VERSION: &str = "1";

#[derive(Default, Clone, Debug)]
pub struct Commit {
    pub root: String,
    pub parent: Option<String>,
    pub time: i64,
    pub note: String,
}

impl Commit {
    pub fn parse(bytes: &[u8]) -> Result<Commit, String> {
        let text = std::str::from_utf8(bytes).map_err(|_| "commit is not utf-8".to_string())?;
        let mut lines = text.lines();
        match lines.next().map(|l| l.split('\t').collect::<Vec<_>>()) {
            Some(ref h) if h.len() == 2 && h[0] == MAGIC && h[1] == VERSION => {}
            _ => return Err(format!("not a {MAGIC} v{VERSION}")),
        }
        let mut c = Commit::default();
        for line in lines {
            let f: Vec<&str> = line.splitn(2, '\t').collect();
            if f.len() != 2 {
                continue;
            }
            match f[0] {
                "root" => c.root = f[1].into(),
                "parent" => c.parent = Some(f[1].into()),
                "time" => c.time = f[1].parse().unwrap_or(0),
                "note" => c.note = f[1].into(),
                _ => {}
            }
        }
        if c.root.is_empty() {
            return Err("commit has no root".into());
        }
        Ok(c)
    }

    pub fn render(&self) -> Vec<u8> {
        let mut s = format!("{MAGIC}\t{VERSION}\nroot\t{}\n", self.root);
        if let Some(p) = &self.parent {
            s.push_str(&format!("parent\t{p}\n"));
        }
        s.push_str(&format!("time\t{}\nnote\t{}\n", self.time, self.note));
        s.into_bytes()
    }
}

pub fn load(store: &Store, hash: &str) -> Result<Commit, String> {
    let bytes = store.read(hash).map_err(|e| format!("commit {hash}: {e}"))?;
    Commit::parse(&bytes)
}

/// Write a commit and move HEAD onto it. Every namespace mutation goes through
/// here, which is why there is no separate log file to fall out of sync.
pub fn commit(store: &Store, root: &str, note: &str) -> Result<String, String> {
    let parent = store.head().ok();
    let time = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0);
    let c = Commit { root: root.into(), parent, time, note: note.into() };
    let hash = store.put(&c.render(), false).map_err(|e| e.to_string())?;
    store.set_head(&hash).map_err(|e| e.to_string())?;
    Ok(hash)
}

/// Newest first, following parent pointers.
pub fn history(store: &Store, from: &str) -> Vec<(String, Commit)> {
    let mut out = Vec::new();
    let mut cursor = Some(from.to_string());
    while let Some(h) = cursor {
        match load(store, &h) {
            Ok(c) => {
                cursor = c.parent.clone();
                out.push((h, c));
            }
            Err(_) => break,
        }
    }
    out
}

/// The root manifest HEAD currently points at.
pub fn head_root(store: &Store) -> Result<String, String> {
    let head = store
        .head()
        .map_err(|_| "no namespace yet; run `graft :init`".to_string())?;
    Ok(load(store, &head)?.root)
}
