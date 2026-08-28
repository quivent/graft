//! Content-addressed object store. Manifests and leaf binaries are the same kind
//! of thing here: immutable blobs named by their BLAKE3 hash.

use std::fs;
use std::io;
use std::path::{Path, PathBuf};

pub const HASH_PREFIX: &str = "b3:";

pub struct Store {
    pub home: PathBuf,
}

impl Store {
    pub fn open() -> Store {
        let home = match std::env::var_os("GRAFT_HOME") {
            Some(v) => PathBuf::from(v),
            None => {
                let base = std::env::var_os("HOME").expect("HOME is unset");
                PathBuf::from(base).join(".graft")
            }
        };
        Store { home }
    }

    pub fn objects(&self) -> PathBuf {
        self.home.join("objects")
    }
    pub fn head_path(&self) -> PathBuf {
        self.home.join("HEAD")
    }

    /// objects/<first two hex>/<rest> — the usual fanout, so a store with many
    /// thousands of leaves does not end up as one enormous directory.
    pub fn object_path(&self, hash: &str) -> PathBuf {
        let hex = hash.strip_prefix(HASH_PREFIX).unwrap_or(hash);
        let (shard, rest) = hex.split_at(2.min(hex.len()));
        self.objects().join(shard).join(rest)
    }

    pub fn read(&self, hash: &str) -> io::Result<Vec<u8>> {
        fs::read(self.object_path(hash))
    }

    /// Write bytes and return their hash. Writing an object that already exists
    /// is a no-op, so grafting the same pack twice costs nothing.
    pub fn put(&self, bytes: &[u8], executable: bool) -> io::Result<String> {
        let hash = hash_bytes(bytes);
        let dest = self.object_path(&hash);
        if dest.exists() {
            return Ok(hash);
        }
        fs::create_dir_all(dest.parent().unwrap())?;
        // Write to a temp name in the same directory, then rename, so a reader
        // never sees a half-written object under its final hash.
        let tmp = dest.with_extension("tmp");
        fs::write(&tmp, bytes)?;
        set_mode(&tmp, executable)?;
        fs::rename(&tmp, &dest)?;
        Ok(hash)
    }

    pub fn head(&self) -> io::Result<String> {
        let raw = fs::read_to_string(self.head_path())?;
        Ok(raw.trim().to_string())
    }

    pub fn set_head(&self, hash: &str) -> io::Result<()> {
        fs::create_dir_all(&self.home)?;
        fs::write(self.head_path(), format!("{hash}\n"))
    }
}

pub fn hash_bytes(bytes: &[u8]) -> String {
    format!("{HASH_PREFIX}{}", blake3::hash(bytes).to_hex())
}

pub fn short(hash: &str) -> &str {
    let hex = hash.strip_prefix(HASH_PREFIX).unwrap_or(hash);
    &hex[..8.min(hex.len())]
}

#[cfg(unix)]
fn set_mode(path: &Path, executable: bool) -> io::Result<()> {
    use std::os::unix::fs::PermissionsExt;
    let mode = if executable { 0o555 } else { 0o444 };
    fs::set_permissions(path, fs::Permissions::from_mode(mode))
}

#[cfg(not(unix))]
fn set_mode(_path: &Path, _executable: bool) -> io::Result<()> {
    Ok(())
}
