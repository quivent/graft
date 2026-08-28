//! A node is a *manifest*: a binary record listing its children.
//!
//! v1 was tab-separated text with a 67-character hex digest in every record.
//! Measured on a 169-command node, 75% of the file was derivable or repeated:
//! 55.8% was one digest restated 140 times, 11.1% an argv[0] that was always
//! the name plus a prefix, 5.6% a size obtainable from stat().
//!
//! v2 interns digests, stores them raw, drops size, and omits argv[0] when it
//! is derivable from the source filename.
//!
//!   magic     "GRFTMF2\0"              8
//!   u16 nents, u16 ndigests
//!   u32 desc_off, u32 origin_off       offsets into the blob; 0 means absent
//!   digests[ndigests]                  32 raw bytes each, interned
//!   entries[nents]                     16 bytes each:
//!       u8  kind, u8 flags, u16 target, u32 name, u32 desc, u32 arg0
//!   blob                               NUL-terminated strings; blob[0] = 0
//!
//! `target` is an index into the digest table, except for Ref, where it is
//! unused and the path lives at `arg0`... no: refs keep their path in the blob
//! and set kind = Ref with `name`/`desc` as usual and the path at `target_off`
//! stored in a u32 slot reused from `arg0`. See `Entry::target`.

use std::collections::HashMap;

pub const MAGIC: &[u8; 8] = b"GRFTMF2\0";
pub const HDR: usize = 8 + 2 + 2 + 4 + 4;
pub const SLOT: usize = 16;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub enum Kind {
    Node = 0,
    Leaf = 1,
    /// A mappable object: a shared object exporting `cmd_main`, reached by a
    /// jump from a resident host rather than by execve.
    Obj = 2,
    /// Not in the store: the target is an absolute path. Needed because a
    /// hardened OS refuses to execute some binaries away from their original
    /// location, so a namespace must be able to name what it cannot hold.
    Ref = 3,
}

impl Kind {
    pub fn tag(self) -> &'static str {
        match self {
            Kind::Node => "node",
            Kind::Leaf => "leaf",
            Kind::Obj => "obj",
            Kind::Ref => "ref",
        }
    }
    fn from_u8(v: u8) -> Kind {
        match v {
            0 => Kind::Node,
            2 => Kind::Obj,
            3 => Kind::Ref,
            _ => Kind::Leaf,
        }
    }
}

#[derive(Clone, Debug)]
pub struct Entry {
    pub kind: Kind,
    pub name: String,
    /// Store digest for Node/Leaf/Obj; absolute path for Ref.
    pub hash: String,
    /// argv[0] when it differs from the name; empty otherwise.
    pub arg0: String,
    pub desc: String,
}

#[derive(Clone, Debug, Default)]
pub struct Manifest {
    pub desc: String,
    pub origin: String,
    pub entries: Vec<Entry>,
}

fn u16le(b: &[u8], at: usize) -> usize { u16::from_le_bytes([b[at], b[at + 1]]) as usize }
fn u32le(b: &[u8], at: usize) -> usize {
    u32::from_le_bytes([b[at], b[at + 1], b[at + 2], b[at + 3]]) as usize
}

fn cstr(blob: &[u8], off: usize) -> String {
    if off == 0 || off >= blob.len() { return String::new(); }
    let end = blob[off..].iter().position(|&c| c == 0).unwrap_or(0) + off;
    String::from_utf8_lossy(&blob[off..end]).into_owned()
}

impl Manifest {
    pub fn parse(bytes: &[u8]) -> Result<Manifest, String> {
        if bytes.len() < HDR || &bytes[..8] != MAGIC {
            return Err("not a graft manifest v2".into());
        }
        let nents = u16le(bytes, 8);
        let ndig = u16le(bytes, 10);
        let desc_off = u32le(bytes, 12);
        let origin_off = u32le(bytes, 16);

        let dig_at = HDR;
        let ent_at = dig_at + ndig * 32;
        let blob_at = ent_at + nents * SLOT;
        if bytes.len() < blob_at {
            return Err("manifest truncated".into());
        }
        let blob = &bytes[blob_at..];

        let mut m = Manifest {
            desc: cstr(blob, desc_off),
            origin: cstr(blob, origin_off),
            entries: Vec::with_capacity(nents),
        };
        for i in 0..nents {
            let s = ent_at + i * SLOT;
            let kind = Kind::from_u8(bytes[s]);
            let flags = bytes[s + 1];
            let target = u16le(bytes, s + 2);
            let name = cstr(blob, u32le(bytes, s + 4));
            let desc = cstr(blob, u32le(bytes, s + 8));
            let extra = u32le(bytes, s + 12);
            let hash = if kind == Kind::Ref {
                cstr(blob, extra)                       // refs carry a path
            } else {
                let d = dig_at + target * 32;
                if d + 32 > bytes.len() { return Err("digest index out of range".into()); }
                format!("b3:{}", hex(&bytes[d..d + 32]))
            };
            let arg0 = if kind == Kind::Ref {
                if flags & 2 != 0 { cstr(blob, extra + hash.len() + 1) } else { String::new() }
            } else if flags & 1 != 0 {
                cstr(blob, extra)
            } else {
                String::new()
            };
            m.entries.push(Entry { kind, name, hash, arg0, desc });
        }
        Ok(m)
    }

    pub fn render(&self) -> Vec<u8> {
        // Canonical: children sorted by name, digests interned in the order
        // they are first referenced after sorting. Identical children must
        // produce identical bytes or the merkle property does not hold.
        let mut entries = self.entries.clone();
        entries.sort_by(|a, b| a.name.cmp(&b.name));

        let mut digests: Vec<[u8; 32]> = Vec::new();
        let mut dindex: HashMap<String, usize> = HashMap::new();
        for e in &entries {
            if e.kind == Kind::Ref { continue; }
            if !dindex.contains_key(&e.hash) {
                if let Some(raw) = unhex(&e.hash) {
                    dindex.insert(e.hash.clone(), digests.len());
                    digests.push(raw);
                }
            }
        }

        let mut blob: Vec<u8> = vec![0];                // offset 0 means absent
        // Deduplicate. Without this a record whose description equals its name
        // stores the string twice, which was 6,241 wasted bytes in one node.
        let mut seen: HashMap<String, u32> = HashMap::new();
        let mut intern = |s: &str, blob: &mut Vec<u8>, seen: &mut HashMap<String, u32>| -> u32 {
            if s.is_empty() { return 0; }
            if let Some(&at) = seen.get(s) { return at; }
            let at = blob.len() as u32;
            blob.extend_from_slice(s.as_bytes());
            blob.push(0);
            seen.insert(s.to_string(), at);
            at
        };
        let desc_off = intern(&self.desc, &mut blob, &mut seen);
        let origin_off = intern(&self.origin, &mut blob, &mut seen);

        let mut slots = Vec::with_capacity(entries.len() * SLOT);
        for e in &entries {
            let name_off = intern(&e.name, &mut blob, &mut seen);
            let d_off = intern(&e.desc, &mut blob, &mut seen);
            let (target, extra, flags) = if e.kind == Kind::Ref {
                // path, then argv[0] immediately after it, so one offset reaches
                // both: arg0 begins at extra + strlen(path) + 1
                if e.arg0.is_empty() {
                    (0u16, intern(&e.hash, &mut blob, &mut seen), 0u8)
                } else {
                    let at = blob.len() as u32;
                    blob.extend_from_slice(e.hash.as_bytes());
                    blob.push(0);
                    blob.extend_from_slice(e.arg0.as_bytes());
                    blob.push(0);
                    (0u16, at, 2u8)
                }
            } else {
                let ix = *dindex.get(&e.hash).unwrap_or(&0) as u16;
                if e.arg0.is_empty() { (ix, 0, 0) }
                else { (ix, intern(&e.arg0, &mut blob, &mut seen), 1) }
            };
            slots.push(e.kind as u8);
            slots.push(flags);
            slots.extend_from_slice(&target.to_le_bytes());
            slots.extend_from_slice(&name_off.to_le_bytes());
            slots.extend_from_slice(&d_off.to_le_bytes());
            slots.extend_from_slice(&extra.to_le_bytes());
        }

        let mut out = Vec::with_capacity(HDR + digests.len() * 32 + slots.len() + blob.len());
        out.extend_from_slice(MAGIC);
        out.extend_from_slice(&(entries.len() as u16).to_le_bytes());
        out.extend_from_slice(&(digests.len() as u16).to_le_bytes());
        out.extend_from_slice(&desc_off.to_le_bytes());
        out.extend_from_slice(&origin_off.to_le_bytes());
        for d in &digests { out.extend_from_slice(d); }
        out.extend_from_slice(&slots);
        out.extend_from_slice(&blob);
        out
    }

    pub fn get(&self, name: &str) -> Option<&Entry> {
        self.entries.iter().find(|e| e.name == name)
    }
    pub fn put(&mut self, entry: Entry) {
        match self.entries.iter_mut().find(|e| e.name == entry.name) {
            Some(slot) => *slot = entry,
            None => self.entries.push(entry),
        }
    }
}

fn hex(b: &[u8]) -> String {
    let mut s = String::with_capacity(b.len() * 2);
    for x in b { s.push_str(&format!("{x:02x}")); }
    s
}
fn unhex(h: &str) -> Option<[u8; 32]> {
    let h = h.strip_prefix("b3:")?;
    if h.len() != 64 { return None; }
    let mut out = [0u8; 32];
    for i in 0..32 {
        out[i] = u8::from_str_radix(&h[i * 2..i * 2 + 2], 16).ok()?;
    }
    Some(out)
}

/// Names share a lexical space with shell words, so keep them boring. The
/// restriction is also what makes the `:` prefix on builtins collision-proof.
pub fn valid_name(name: &str) -> bool {
    !name.is_empty()
        && name.len() <= 64
        && name.chars().all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-' || c == '_')
}
