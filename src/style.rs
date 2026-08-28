//! Colour is a rendering decision, not a content decision. Every line the tool
//! writes carries its escapes; they are stripped on the way out when stdout is
//! not a terminal or NO_COLOR is set, so `graft :log | grep` behaves.

use std::io::IsTerminal;
use std::sync::OnceLock;

fn enabled() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        std::env::var_os("NO_COLOR").is_none() && std::io::stdout().is_terminal()
    })
}

pub fn out(s: String) {
    if enabled() {
        print!("{s}");
    } else {
        print!("{}", strip(&s));
    }
}

pub fn err(s: String) {
    let on = std::env::var_os("NO_COLOR").is_none() && std::io::stderr().is_terminal();
    eprint!("{}", if on { s } else { strip(&s) });
}

/// Drop CSI ... m sequences. Nothing else is ever emitted.
fn strip(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    let mut chars = s.chars();
    while let Some(c) = chars.next() {
        if c != '\x1b' {
            out.push(c);
            continue;
        }
        if chars.next() != Some('[') {
            continue;
        }
        for c in chars.by_ref() {
            if c.is_ascii_alphabetic() {
                break;
            }
        }
    }
    out
}

#[macro_export]
macro_rules! say {
    () => { $crate::style::out("\n".to_string()) };
    ($($a:tt)*) => { $crate::style::out(format!("{}\n", format_args!($($a)*))) };
}
