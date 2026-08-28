//! A compiled index: the entire namespace flattened into one open-addressed
//! table, keyed on the full command path.
//!
//! The walk today reads six files and linear-scans each. This resolves
//! `git version` in ONE probe of ONE file. At 256 commands the table is 4 KB —
//! a single page — which is the whole point: the namespace stops being
//! something you read and becomes something you hold.
//!
//! Layout, little-endian:
//!   magic   "GRFTIDX1"        8
//!   nslots  u32               power of two
//!   nents   u32
//!   blob    u32               offset of the string blob
//!   bloblen u32
//!   slots[nslots] x 16 bytes:  hash u32, key u32, val u32, arg0 u32
//!                              (offsets into blob; key==0 means empty)
//!   blob                      NUL-terminated strings
//!
//! `val` is a store object path for a leaf, or the absolute path for a ref.

use crate::manifest::{Kind, Manifest};
use crate::store::Store;

pub const MAGIC: &[u8; 8] = b"GRFTIDX1";
pub const SLOT: usize = 16;

pub fn fnv1a(s: &str) -> u32 {
    let mut h: u32 = 2166136261;
    for b in s.bytes() {
        h ^= b as u32;
        h = h.wrapping_mul(16777619);
    }
    h
}

struct Ent {
    key: String,
    val: String,
    arg0: String,
    /// 0 = exec (leaf or ref), 1 = map and jump (obj)
    kind: u8,
}

fn walk(store: &Store, node: &str, prefix: &[String], out: &mut Vec<Ent>) -> Result<(), String> {
    let m = Manifest::parse(&store.read(node).map_err(|e| e.to_string())?)?;
    for e in &m.entries {
        let mut path = prefix.to_vec();
        path.push(e.name.clone());
        match e.kind {
            Kind::Node => walk(store, &e.hash, &path, out)?,
            Kind::Leaf | Kind::Ref | Kind::Obj => out.push(Ent {
                key: path.join(" "),
                val: if e.kind == Kind::Ref {
                    e.hash.clone()
                } else {
                    store.object_path(&e.hash).to_string_lossy().into_owned()
                },
                arg0: e.arg0.clone(),
                kind: if e.kind == Kind::Obj { 1 } else { 0 },
            }),
        }
    }
    Ok(())
}

pub fn build(store: &Store, root: &str) -> Result<(Vec<u8>, usize, usize), String> {
    let mut ents = Vec::new();
    walk(store, root, &[], &mut ents)?;
    // load factor under 0.5 keeps probe chains short
    let mut nslots = 16usize;
    while nslots < ents.len() * 2 {
        nslots <<= 1;
    }

    // Offsets are ABSOLUTE file offsets, not blob-relative. A reader that
    // forgets to add the blob base silently matches nothing and falls back to
    // the slow path without ever reporting an error, which is exactly what
    // happened the first time.
    let header = 8 + 16;
    let blob_off = header + nslots * SLOT;

    let mut blob: Vec<u8> = vec![0]; // blob[0] reserved so offset 0 means "empty"
    let intern = |s: &str, blob: &mut Vec<u8>| -> u32 {
        if s.is_empty() {
            return 0;
        }
        let at = (blob_off + blob.len()) as u32;
        blob.extend_from_slice(s.as_bytes());
        blob.push(0);
        at
    };

    let mut slots = vec![0u8; nslots * SLOT];
    for e in &ents {
        let h = fnv1a(&e.key);
        let mut i = (h as usize) & (nslots - 1);
        // linear probing; key offset 0 marks a free slot
        while slots[i * SLOT + 4..i * SLOT + 8] != [0, 0, 0, 0] {
            i = (i + 1) & (nslots - 1);
        }
        let k = intern(&e.key, &mut blob);
        let v = intern(&e.val, &mut blob);
        let a = intern(&e.arg0, &mut blob);
        let s = &mut slots[i * SLOT..i * SLOT + SLOT];
        s[0..4].copy_from_slice(&h.to_le_bytes());
        s[4..8].copy_from_slice(&k.to_le_bytes());
        s[8..12].copy_from_slice(&v.to_le_bytes());
        // arg0 offset in the low 24 bits, dispatch kind in the top byte
        s[12..16].copy_from_slice(&((a & 0x00ff_ffff) | ((e.kind as u32) << 24)).to_le_bytes());
    }

    let mut out = Vec::with_capacity(blob_off + blob.len());
    out.extend_from_slice(MAGIC);
    out.extend_from_slice(&(nslots as u32).to_le_bytes());
    out.extend_from_slice(&(ents.len() as u32).to_le_bytes());
    out.extend_from_slice(&(blob_off as u32).to_le_bytes());
    out.extend_from_slice(&(blob.len() as u32).to_le_bytes());
    out.extend_from_slice(&slots);
    out.extend_from_slice(&blob);
    Ok((out, ents.len(), nslots))
}
