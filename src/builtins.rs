//! The meta layer. These live behind a `:` prefix, which can never collide with
//! a grafted name because names are restricted to [a-z0-9_-]. The alternative —
//! reserving real words like `add` and `log` — would make the namespace's own
//! vocabulary hostage to the tool's.

use crate::index;
use crate::style;
use crate::commit;
use crate::dispatch::{self, Resolved};
use crate::manifest::{valid_name, Entry, Kind, Manifest};
use crate::pack;
use crate::store::{self, Store};

pub fn run(store: &Store, verb: &str, args: &[String]) -> Result<(), String> {
    match verb {
        ":init" => init(store),
        ":add" => add(store, args),
        ":desc" => desc(store, args),
        ":index" => reindex(store, true),
        ":log" => log(store),
        ":ls" => ls(store, args),
        ":which" => which(store, args),
        ":root" => root(store),
        ":rollback" => rollback(store, args),
        ":help" => {
            style::out(help_text());
            Ok(())
        }
        other => Err(format!("unknown builtin `{other}`\n  see: graft :help")),
    }
}

pub fn help_text() -> String {
    "
  \x1b[1mgraft\x1b[0m — a CLI namespace you mount things into

  \x1b[2mThe command tree is a merkle DAG of content-addressed manifests.
  Nodes are data, only leaves are binaries, dispatch is one execve,
  and every change to the namespace is a commit.\x1b[0m

  \x1b[36mgraft <path...>\x1b[0m             walk the namespace and run a leaf
  \x1b[36mgraft <path...> --help\x1b[0m      list what lives at a node

  \x1b[36mgraft :init\x1b[0m                 create an empty namespace
  \x1b[36mgraft :add <pack> --at p/q\x1b[0m  compile a pack and graft it at p/q
  \x1b[36mgraft :desc p/q <text>\x1b[0m      describe a node
  \x1b[36mgraft :ls [path...]\x1b[0m         list a node
  \x1b[36mgraft :which <path...>\x1b[0m      resolve a path to its object
  \x1b[36mgraft :log\x1b[0m                  walk the commit chain
  \x1b[36mgraft :root\x1b[0m                 current commit and root
  \x1b[36mgraft :rollback <commit>\x1b[0m    commit an older root back onto HEAD

"
    .to_string()
}

/// Compile the whole namespace into one flat table. Regenerated on every
/// mutation, so the fast path can resolve any command with a single probe of a
/// single file instead of walking the tree a file at a time.
fn reindex(store: &Store, loud: bool) -> Result<(), String> {
    let root = commit::head_root(store)?;
    let (bytes, ents, slots) = index::build(store, &root)?;
    let tmp = store.home.join("index.tmp");
    std::fs::write(&tmp, &bytes).map_err(|e| e.to_string())?;
    std::fs::rename(&tmp, store.home.join("index")).map_err(|e| e.to_string())?;
    if loud {
        say!(
            "  indexed {ents} commands into {slots} slots  \x1b[2m({} KB, {} B/cmd)\x1b[0m",
            bytes.len() / 1024,
            if ents > 0 { bytes.len() / ents } else { 0 }
        );
    }
    Ok(())
}

fn empty_manifest(store: &Store, desc: &str) -> Result<String, String> {
    let m = Manifest { desc: desc.to_string(), ..Default::default() };
    store.put(&m.render(), false).map_err(|e| e.to_string())
}

fn init(store: &Store) -> Result<(), String> {
    if store.head_path().exists() {
        return Err(format!("{} already has a namespace", store.home.display()));
    }
    let root = empty_manifest(store, "your namespace")?;
    let head = commit::commit(store, &root, "init")?;
    reindex(store, false)?;
    say!("  namespace at {}", store.home.display());
    say!("  commit {}  root {}", store::short(&head), store::short(&root));
    Ok(())
}

/// The merkle rewrite. Placing a child re-renders every manifest from the
/// insertion point up to the root, so the root hash names the whole namespace
/// exactly — which is what makes history and rollback fall out for free.
fn graft_at(store: &Store, node: &str, path: &[String], child: Entry) -> Result<String, String> {
    let bytes = store.read(node).map_err(|e| e.to_string())?;
    let mut m = Manifest::parse(&bytes)?;
    let seg = &path[0];

    let placed = if path.len() == 1 {
        Entry { name: seg.clone(), ..child }
    } else {
        let (below, desc) = match m.get(seg) {
            Some(e) if e.kind == Kind::Node => (e.hash.clone(), e.desc.clone()),
            Some(_) => return Err(format!("`{seg}` is a leaf; cannot graft beneath it")),
            None => (empty_manifest(store, "")?, String::new()),
        };
        let hash = graft_at(store, &below, &path[1..], child)?;
        Entry { kind: Kind::Node, name: seg.clone(), hash, arg0: String::new(), desc }
    };

    m.put(placed);
    store.put(&m.render(), false).map_err(|e| e.to_string())
}

fn split_path(at: &str) -> Result<Vec<String>, String> {
    let path: Vec<String> = at.split('/').filter(|s| !s.is_empty()).map(String::from).collect();
    if path.is_empty() {
        return Err("that path is empty".into());
    }
    match path.iter().find(|s| !valid_name(s)) {
        Some(bad) => Err(format!("`{bad}` is not a valid name (a-z 0-9 - _)")),
        None => Ok(path),
    }
}

/// Walk from the root to the entry naming `path`, without loading the target.
fn lookup(store: &Store, root: &str, path: &[String]) -> Result<Entry, String> {
    let mut node = root.to_string();
    for (i, seg) in path.iter().enumerate() {
        let m = Manifest::parse(&store.read(&node).map_err(|e| e.to_string())?)?;
        let e = m.get(seg).ok_or_else(|| format!("`{}` does not exist", path[..=i].join("/")))?;
        if i + 1 == path.len() {
            return Ok(e.clone());
        }
        if e.kind != Kind::Node {
            return Err(format!("`{}` is a leaf", path[..=i].join("/")));
        }
        node = e.hash.clone();
    }
    Err("empty path".into())
}

fn add(store: &Store, args: &[String]) -> Result<(), String> {
    let (mut source, mut at) = (None, None);
    let mut it = args.iter();
    while let Some(a) = it.next() {
        match a.as_str() {
            "--at" => at = Some(it.next().ok_or("--at wants a path, e.g. --at media/image")?.clone()),
            o if o.starts_with('-') => return Err(format!("unknown flag `{o}`")),
            o => source = Some(o.to_string()),
        }
    }
    let source = source.ok_or("usage: graft :add <pack-dir> --at <path>")?;
    let path = split_path(&at.ok_or("graft :add needs --at <path>, e.g. --at media/image")?)?;

    let root = commit::head_root(store)?;
    let built = pack::compile(store, std::path::Path::new(&source))?;
    let child = Entry { kind: Kind::Node, name: String::new(), hash: built.hash.clone(), arg0: String::new(), desc: built.desc.clone() };
    let new_root = graft_at(store, &root, &path, child)?;

    if new_root == root {
        say!("  already grafted, namespace unchanged ({})", store::short(&root));
        return Ok(());
    }
    let head = commit::commit(store, &new_root, &format!("add {source} at {}", path.join("/")))?;
    reindex(store, false)?;
    say!("  \x1b[32m✓\x1b[0m grafted \x1b[1m{}\x1b[0m at \x1b[36mgraft {}\x1b[0m", built.desc, path.join(" "));
    say!("    subtree {}   {} leaves", store::short(&built.hash), built.leaves);
    say!("    commit  {}   root {} \x1b[2m(was {})\x1b[0m", store::short(&head), store::short(&new_root), store::short(&root));
    Ok(())
}

fn desc(store: &Store, args: &[String]) -> Result<(), String> {
    if args.len() < 2 {
        return Err("usage: graft :desc <path> <text>".into());
    }
    let path = split_path(&args[0])?;
    let text = args[1..].join(" ");
    let root = commit::head_root(store)?;
    let entry = Entry { desc: text.clone(), ..lookup(store, &root, &path)? };
    let new_root = graft_at(store, &root, &path, entry)?;
    let head = commit::commit(store, &new_root, &format!("desc {} = {text}", path.join("/")))?;
    reindex(store, false)?;
    say!("  {} — {text}  \x1b[2m({})\x1b[0m", path.join("/"), store::short(&head));
    Ok(())
}

fn ls(store: &Store, args: &[String]) -> Result<(), String> {
    let root = commit::head_root(store)?;
    match dispatch::resolve(store, &root, args)? {
        Resolved::Node { manifest, path } => {
            style::out(dispatch::render_help(&manifest, &path));
            Ok(())
        }
        Resolved::Leaf { path, hash, .. } => {
            say!("  {} is a leaf ({})", dispatch::display_path(&path), store::short(&hash));
            Ok(())
        }
    }
}

fn which(store: &Store, args: &[String]) -> Result<(), String> {
    if args.is_empty() {
        return Err("usage: graft :which <path...>".into());
    }
    let root = commit::head_root(store)?;
    let e = lookup(store, &root, args)?;
    let kind = if e.kind == Kind::Node { "node" } else { "leaf" };
    say!("  graft {}  \x1b[2m{kind}\x1b[0m", args.join(" "));
    say!("  {}", e.hash);
    say!("  {}", store.object_path(&e.hash).display());
    // size is no longer carried in the record; stat the object instead
    if let Ok(md) = std::fs::metadata(store.object_path(&e.hash)) {
        say!("  {} bytes", md.len());
    }
    Ok(())
}

fn root(store: &Store) -> Result<(), String> {
    let head = store.head().map_err(|_| "no namespace yet; run `graft :init`".to_string())?;
    let c = commit::load(store, &head)?;
    say!("  commit {head}");
    say!("  root   {}", c.root);
    Ok(())
}

/// Append-only: rolling back commits the older root forward rather than moving
/// HEAD backwards, so nothing is ever orphaned.
fn rollback(store: &Store, args: &[String]) -> Result<(), String> {
    let want = args.first().ok_or("usage: graft :rollback <commit>")?;
    let head = store.head().map_err(|e| e.to_string())?;
    let hit = commit::history(store, &head)
        .into_iter()
        .find(|(h, _)| h.contains(want.as_str()) || store::short(h) == want.as_str())
        .ok_or_else(|| format!("no commit in this history matches `{want}`"))?;
    let new = commit::commit(store, &hit.1.root, &format!("rollback to {}", store::short(&hit.0)))?;
    reindex(store, false)?;
    say!("  root is now {} \x1b[2m(from {})\x1b[0m", store::short(&hit.1.root), store::short(&hit.0));
    say!("  commit {}", store::short(&new));
    Ok(())
}

fn log(store: &Store) -> Result<(), String> {
    let head = store.head().map_err(|_| "no namespace yet; run `graft :init`".to_string())?;
    say!();
    for (i, (hash, c)) in commit::history(store, &head).into_iter().enumerate() {
        let marker = if i == 0 { "\x1b[32m*\x1b[0m" } else { "\x1b[2m·\x1b[0m" };
        say!(
            "  {marker} \x1b[33m{}\x1b[0m  \x1b[2mroot {}\x1b[0m  \x1b[2m{}\x1b[0m  {}",
            store::short(&hash),
            store::short(&c.root),
            stamp(c.time),
            c.note
        );
    }
    say!();
    Ok(())
}

/// Unix seconds to `YYYY-MM-DD HH:MM` (UTC). Hinnant's civil-from-days.
fn stamp(s: i64) -> String {
    let (days, rem) = (s.div_euclid(86_400), s.rem_euclid(86_400));
    let z = days + 719_468;
    let era = z.div_euclid(146_097);
    let doe = z.rem_euclid(146_097);
    let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let y = yoe + era * 400 + if m <= 2 { 1 } else { 0 };
    format!("{y:04}-{m:02}-{d:02} {:02}:{:02}", rem / 3600, (rem % 3600) / 60)
}
