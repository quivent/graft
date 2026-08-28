//! Walking the namespace and handing off to a leaf.
//!
//! The parsing rule is deliberately rigid, because a flexible one would need
//! per-node flag metadata and that is the thing that sinks these designs:
//!
//!   * The dispatcher owns exactly `--help`/`-h`, and only while standing on a
//!     node. Nothing else.
//!   * A token that names a child is consumed. The first token that does not
//!     ends the walk.
//!   * Once a leaf is reached, every remaining token is forwarded verbatim —
//!     including `--help`. The leaf owns its own surface completely.

use crate::manifest::{Kind, Manifest};
use crate::store::{self, Store};

pub enum Resolved {
    /// Landed on a node with no more path to walk: show its contents.
    Node { manifest: Manifest, path: Vec<String> },
    /// Landed on a leaf: exec it with `rest`.
    Leaf { hash: String, path: Vec<String>, rest: Vec<String>, arg0: String },
}

pub fn resolve(store: &Store, root: &str, args: &[String]) -> Result<Resolved, String> {
    let mut manifest = load(store, root, &[])?;
    let mut path: Vec<String> = Vec::new();
    let mut it = args.iter().enumerate();

    while let Some((i, arg)) = it.next() {
        if arg == "--help" || arg == "-h" {
            return Ok(Resolved::Node { manifest, path });
        }
        let entry = manifest.get(arg).ok_or_else(|| unknown(&manifest, &path, arg))?;
        path.push(arg.clone());
        match entry.kind {
            Kind::Leaf | Kind::Ref | Kind::Obj => {
                return Ok(Resolved::Leaf {
                    hash: entry.hash.clone(),
                    arg0: entry.arg0.clone(),
                    path,
                    rest: args[i + 1..].to_vec(),
                })
            }
            Kind::Node => manifest = load(store, &entry.hash, &path)?,
        }
    }
    Ok(Resolved::Node { manifest, path })
}

fn load(store: &Store, hash: &str, path: &[String]) -> Result<Manifest, String> {
    let bytes = store.read(hash).map_err(|e| {
        format!(
            "cannot read node `{}` ({}): {e}",
            display_path(path),
            store::short(hash)
        )
    })?;
    Manifest::parse(&bytes).map_err(|e| format!("node `{}`: {e}", display_path(path)))
}

fn unknown(manifest: &Manifest, path: &[String], arg: &str) -> String {
    let mut msg = format!("`{}` has no child `{arg}`", display_path(path));
    let budget = 1 + arg.len() / 4;
    let mut near: Vec<(usize, &str)> = manifest
        .entries
        .iter()
        .map(|e| (distance(arg, &e.name), e.name.as_str()))
        .filter(|(d, n)| *d <= budget || n.starts_with(arg))
        .collect();
    near.sort();
    let near: Vec<&str> = near.into_iter().map(|(_, n)| n).collect();
    if !near.is_empty() {
        msg.push_str(&format!("\n  did you mean: {}", near.join(", ")));
    }
    msg.push_str("\n  see: graft ");
    msg.push_str(&path.join(" "));
    msg.push_str(if path.is_empty() { "--help" } else { " --help" });
    msg
}

pub fn display_path(path: &[String]) -> String {
    if path.is_empty() {
        "graft".to_string()
    } else {
        format!("graft {}", path.join(" "))
    }
}

/// Replace this process with the leaf. Not fork+wait: exec means signals, exit
/// codes, the tty and stdin all pass through with nothing to plumb, and no
/// supervising process is left sitting on the stack.
#[cfg(unix)]
pub fn exec_leaf(store: &Store, hash: &str, path: &[String], rest: &[String], arg0: &str) -> Result<(), String> {
    use std::os::unix::process::CommandExt;

    // a ref carries an absolute path where a leaf carries a store hash
    let bin = if hash.starts_with('/') { std::path::PathBuf::from(hash) } else { store.object_path(hash) };
    if !bin.exists() {
        return Err(format!(
            "leaf `{}` is pinned to {} but that object is not in the store\n  \
             the namespace was copied without its objects; re-graft the pack",
            display_path(path),
            store::short(hash)
        ));
    }
    let err = std::process::Command::new(&bin)
        .arg0(if arg0.is_empty() { path.last().map(String::as_str).unwrap_or("graft") } else { arg0 })
        .args(rest)
        .exec();
    Err(format!("exec {}: {err}", bin.display()))
}

pub fn render_help(manifest: &Manifest, path: &[String]) -> String {
    let mut out = String::new();
    out.push('\n');
    out.push_str(&format!("  \x1b[1m{}\x1b[0m", display_path(path)));
    if !manifest.desc.is_empty() {
        out.push_str(&format!(" — {}", manifest.desc));
    }
    out.push('\n');
    if !manifest.origin.is_empty() {
        out.push_str(&format!("  \x1b[2m{}\x1b[0m\n", manifest.origin));
    }
    out.push('\n');

    if manifest.entries.is_empty() {
        out.push_str("  (empty — graft something in with `graft :add`)\n\n");
        return out;
    }

    let mut entries = manifest.entries.clone();
    entries.sort_by(|a, b| (a.kind != Kind::Node, &a.name).cmp(&(b.kind != Kind::Node, &b.name)));
    let width = entries.iter().map(|e| e.name.len()).max().unwrap_or(0);

    for e in &entries {
        let name = match e.kind {
            Kind::Node => format!("{}/", e.name),
            Kind::Ref => format!("{}*", e.name),
            Kind::Obj => format!("{}~", e.name),
            Kind::Leaf => e.name.clone(),
        };
        out.push_str(&format!(
            "  \x1b[36m{:<w$}\x1b[0m  {:<44}\x1b[2m{}\x1b[0m\n",
            name,
            e.desc,
            if e.hash.starts_with('/') { "reference" } else { store::short(&e.hash) },
            w = width + 1
        ));
    }
    out.push('\n');
    out
}

/// Levenshtein, two rows. Only ever run on a typo, against one node's children.
fn distance(a: &str, b: &str) -> usize {
    let (a, b): (Vec<char>, Vec<char>) = (a.chars().collect(), b.chars().collect());
    let mut prev: Vec<usize> = (0..=b.len()).collect();
    let mut cur = vec![0; b.len() + 1];
    for i in 1..=a.len() {
        cur[0] = i;
        for j in 1..=b.len() {
            let sub = prev[j - 1] + usize::from(a[i - 1] != b[j - 1]);
            cur[j] = sub.min(prev[j] + 1).min(cur[j - 1] + 1);
        }
        std::mem::swap(&mut prev, &mut cur);
    }
    prev[b.len()]
}
