//! Data-directory access. Every byte the tool writes goes through this module
//! and lands under a single root directory.

use std::collections::BTreeMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

use serde::de::DeserializeOwned;
use serde::Serialize;

use crate::error::{PkgError, Result};
use crate::model::{InstalledFile, ReposFile};

pub struct Store {
    root: PathBuf,
}

/// Outcome of inspecting one state file.
pub enum ReadState<T> {
    /// File does not exist.
    Missing,
    /// File exists but is empty or whitespace only: treated as absent.
    Empty,
    /// File exists but does not parse.
    Malformed(String),
    /// File parsed successfully.
    Ok(T),
}

/// Default data directory: `<home>/.pkg` (USERPROFILE on Windows, HOME
/// elsewhere). Explicit `--data-dir` wins, then `$PKG_DATA_DIR`.
fn default_data_dir() -> Result<PathBuf> {
    let home = std::env::var_os("USERPROFILE")
        .or_else(|| std::env::var_os("HOME"))
        .filter(|v| !v.is_empty())
        .map(PathBuf::from);
    match home {
        Some(home) => Ok(home.join(".pkg")),
        None => Err(PkgError::failure(
            "cannot determine the home directory; pass --data-dir or set PKG_DATA_DIR".to_string(),
        )),
    }
}

impl Store {
    pub fn open(explicit: Option<&Path>) -> Result<Store> {
        let root = match explicit {
            Some(p) => p.to_path_buf(),
            None => default_data_dir()?,
        };
        Ok(Store { root })
    }

    pub fn root(&self) -> &Path {
        &self.root
    }

    pub fn repos_file(&self) -> PathBuf {
        self.root.join("repositories.json")
    }

    pub fn installed_file(&self) -> PathBuf {
        self.root.join("installed.json")
    }

    pub fn config_file(&self) -> PathBuf {
        self.root.join("config.json")
    }

    /// Create the data directory (only called by commands that write).
    pub fn ensure_root(&self) -> Result<()> {
        fs::create_dir_all(&self.root).map_err(|e| {
            PkgError::failure(format!(
                "cannot create data directory '{}': {e}",
                self.root.display()
            ))
        })
    }

    pub fn load_repos(&self) -> Result<ReposFile> {
        self.read_default(&self.repos_file())
    }

    pub fn load_installed(&self) -> Result<InstalledFile> {
        let file: InstalledFile = self.read_default(&self.installed_file())?;
        file.validate()
            .map_err(|m| malformed(&self.installed_file(), m))?;
        Ok(file)
    }

    pub fn load_config(&self) -> Result<BTreeMap<String, String>> {
        self.read_default(&self.config_file())
    }

    pub fn save_repos(&self, file: &ReposFile) -> Result<()> {
        self.write_json(&self.repos_file(), file)
    }

    pub fn save_installed(&self, file: &InstalledFile) -> Result<()> {
        self.write_json(&self.installed_file(), file)
    }

    pub fn save_config(&self, values: &BTreeMap<String, String>) -> Result<()> {
        self.write_json(&self.config_file(), values)
    }

    /// Inspect a state file without turning problems into errors (doctor).
    pub fn read_state<T: DeserializeOwned + Default>(&self, path: &Path) -> ReadState<T> {
        let text = match fs::read_to_string(path) {
            Ok(text) => text,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return ReadState::Missing,
            Err(e) => return ReadState::Malformed(format!("cannot read file: {e}")),
        };
        if text.trim().is_empty() {
            return ReadState::Empty;
        }
        match serde_json::from_str(&text) {
            Ok(value) => ReadState::Ok(value),
            Err(e) => ReadState::Malformed(e.to_string()),
        }
    }

    fn read_default<T: DeserializeOwned + Default>(&self, path: &Path) -> Result<T> {
        match self.read_state::<T>(path) {
            ReadState::Missing | ReadState::Empty => Ok(T::default()),
            ReadState::Ok(value) => Ok(value),
            ReadState::Malformed(m) => Err(malformed(path, m)),
        }
    }

    fn write_json<T: Serialize>(&self, path: &Path, value: &T) -> Result<()> {
        let text = serde_json::to_string_pretty(value)
            .map_err(|e| PkgError::failure(format!("serialization failed: {e}")))?;
        write_atomic(path, &text)
    }
}

fn malformed(path: &Path, detail: String) -> PkgError {
    PkgError::failure(format!(
        "malformed file '{}': {detail} (run `pkg doctor`)",
        path.display()
    ))
}

/// Atomically write `contents` to `path`: write a sibling temp file, fsync,
/// then rename over the destination. An interrupted write never leaves a
/// half-written state file behind.
pub fn write_atomic(path: &Path, contents: &str) -> Result<()> {
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    fs::create_dir_all(parent).map_err(|e| {
        PkgError::failure(format!(
            "cannot create directory '{}': {e}",
            parent.display()
        ))
    })?;
    let name = path
        .file_name()
        .map(|n| n.to_string_lossy().into_owned())
        .unwrap_or_else(|| "state".into());
    let tmp = parent.join(format!(".{name}.tmp"));
    let result = (|| -> std::io::Result<()> {
        let mut file = fs::File::create(&tmp)?;
        file.write_all(contents.as_bytes())?;
        file.sync_all()?;
        fs::rename(&tmp, path)?;
        Ok(())
    })();
    result.map_err(|e| {
        let _ = fs::remove_file(&tmp);
        PkgError::failure(format!("cannot write '{}': {e}", path.display()))
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn atomic_write_creates_and_replaces() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("state.json");
        write_atomic(&path, "one").unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(), "one");
        write_atomic(&path, "two").unwrap();
        assert_eq!(fs::read_to_string(&path).unwrap(), "two");
        // no temp litter
        assert!(!dir.path().join(".state.json.tmp").exists());
    }
}
