#[macro_use]
mod style;
mod builtins;
mod commit;
mod dispatch;
mod index;
mod manifest;
mod pack;
mod store;

use dispatch::Resolved;
use store::Store;

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if let Err(e) = run(&args) {
        style::err(format!("\x1b[31mgraft:\x1b[0m {e}\n"));
        std::process::exit(1);
    }
}

fn run(args: &[String]) -> Result<(), String> {
    let store = Store::open();

    // The meta layer is reserved by a prefix no grafted name can wear.
    if let Some(first) = args.first() {
        if first.starts_with(':') {
            return builtins::run(&store, first, &args[1..]);
        }
    }
    if args.is_empty() || args[0] == "--help" || args[0] == "-h" {
        if !store.head_path().exists() {
            style::out(builtins::help_text());
            return Ok(());
        }
    }

    let root = commit::head_root(&store)?;

    match dispatch::resolve(&store, &root, args)? {
        Resolved::Node { manifest, path } => {
            style::out(dispatch::render_help(&manifest, &path));
            if path.is_empty() {
                say!("  \x1b[2mgraft :help for the meta layer\x1b[0m\n");
            }
            Ok(())
        }
        Resolved::Leaf { hash, path, rest, arg0 } => dispatch::exec_leaf(&store, &hash, &path, &rest, &arg0),
    }
}
