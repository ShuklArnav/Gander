//! Data model: package manifests, repository index, installed state, config.
//!
//! All on-disk state is JSON. Missing or *empty* state files fall back to
//! defaults; malformed files are hard errors (exit code 4) pointing at
//! `pkg doctor`.

use std::collections::BTreeMap;

use semver::{Version, VersionReq};
use serde::{Deserialize, Serialize};

use crate::error::{PkgError, Result};

/// Validate a package or repository name. Returns the failure reason.
///
/// Rules: 1-128 characters, must start with a Unicode alphanumeric, and may
/// contain only Unicode alphanumerics or `.` `-` `_`. Whitespace and path
/// separators are rejected, so names are always safe in file paths and output.
pub fn validate_name_raw(kind: &str, name: &str) -> std::result::Result<(), String> {
    let invalid = |reason: String| Err(format!("invalid {kind} name '{name}': {reason}"));
    if name.is_empty() {
        return invalid("must not be empty".into());
    }
    if name.chars().count() > 128 {
        return invalid("must be at most 128 characters".into());
    }
    if !name.chars().next().is_some_and(char::is_alphanumeric) {
        return invalid("must start with a letter or digit".into());
    }
    if let Some(bad) = name
        .chars()
        .find(|c| !c.is_alphanumeric() && !matches!(c, '.' | '-' | '_'))
    {
        return invalid(format!(
            "must not contain '{bad}' (allowed: letters, digits, '.', '-', '_')"
        ));
    }
    Ok(())
}

/// Like [`validate_name_raw`] but produces a `Usage` error (exit code 2).
pub fn validate_name(kind: &str, name: &str) -> Result<()> {
    validate_name_raw(kind, name).map_err(PkgError::usage)
}

/// Validate a configuration key: must match `[a-z][a-z0-9-]*`.
pub fn validate_config_key(key: &str) -> Result<()> {
    let valid = key.chars().next().is_some_and(|c| c.is_ascii_lowercase())
        && key
            .chars()
            .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-');
    if valid {
        Ok(())
    } else {
        Err(PkgError::usage(format!(
            "invalid configuration key '{key}': keys must match [a-z][a-z0-9-]*"
        )))
    }
}

/// Parse a user-supplied version string (`Usage` error on bad input).
pub fn parse_version(value: &str) -> Result<Version> {
    Version::parse(value).map_err(|e| PkgError::usage(format!("invalid version '{value}': {e}")))
}

/// One package manifest entry.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Package {
    pub name: String,
    pub version: Version,
    #[serde(default)]
    pub description: String,
    /// Required dependencies: package name -> semver requirement.
    #[serde(default)]
    pub dependencies: BTreeMap<String, String>,
    /// Optional dependencies: recorded, never auto-installed.
    #[serde(
        default,
        rename = "optional-dependencies",
        alias = "optional_dependencies"
    )]
    pub optional_dependencies: BTreeMap<String, String>,
}

impl Package {
    /// Validate a manifest loaded from a repository (malformed data -> exit 4).
    pub fn validate(&self) -> std::result::Result<(), String> {
        validate_name_raw("package", &self.name)?;
        for (kind, deps) in [
            ("dependency", &self.dependencies),
            ("optional dependency", &self.optional_dependencies),
        ] {
            for (dep, req) in deps {
                validate_name_raw(kind, dep)?;
                if VersionReq::parse(req).is_err() {
                    return Err(format!(
                        "package '{}': invalid version constraint '{req}' for '{dep}'",
                        self.name
                    ));
                }
            }
        }
        Ok(())
    }
}

/// A repository `index.json`: a list of package manifests.
#[derive(Debug, Deserialize, Default)]
pub struct IndexFile {
    #[serde(default)]
    pub packages: Vec<Package>,
}

/// `repositories.json`: configured repositories, name -> directory path.
#[derive(Debug, Serialize, Deserialize, Default)]
pub struct ReposFile {
    #[serde(default)]
    pub repositories: BTreeMap<String, String>,
}

/// One entry of `installed.json`.
#[derive(Debug, Serialize, Deserialize)]
pub struct InstalledEntry {
    pub version: Version,
    #[serde(default)]
    pub dependencies: BTreeMap<String, String>,
    #[serde(
        default,
        rename = "optional-dependencies",
        alias = "optional_dependencies"
    )]
    pub optional_dependencies: BTreeMap<String, String>,
}

/// `installed.json`: the simulated install set.
#[derive(Debug, Serialize, Deserialize, Default)]
pub struct InstalledFile {
    #[serde(default)]
    pub packages: BTreeMap<String, InstalledEntry>,
}

impl InstalledFile {
    pub fn validate(&self) -> std::result::Result<(), String> {
        for (name, entry) in &self.packages {
            validate_name_raw("installed package", name)?;
            for (kind, deps) in [
                ("dependency", &entry.dependencies),
                ("optional dependency", &entry.optional_dependencies),
            ] {
                for (dep, req) in deps {
                    validate_name_raw(kind, dep)?;
                    if VersionReq::parse(req).is_err() {
                        return Err(format!(
                            "installed package '{name}': invalid version constraint '{req}' for '{dep}'"
                        ));
                    }
                }
            }
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn name_validation_accepts_unicode_and_rejects_junk() {
        assert!(validate_name_raw("package", "base").is_ok());
        assert!(validate_name_raw("package", "café-ui.2_b").is_ok());
        assert!(validate_name_raw("package", "").is_err());
        assert!(validate_name_raw("package", " two words").is_err());
        assert!(validate_name_raw("package", ".leading-dot").is_err());
        assert!(validate_name_raw("package", "-leading-dash").is_err());
        assert!(validate_name_raw("package", "with/slash").is_err());
        let long = "a".repeat(129);
        assert!(validate_name_raw("package", &long).is_err());
    }

    #[test]
    fn config_key_validation() {
        assert!(validate_config_key("color").is_ok());
        assert!(validate_config_key("a-1").is_ok());
        assert!(validate_config_key("Color").is_err());
        assert!(validate_config_key("1x").is_err());
        assert!(validate_config_key("").is_err());
        assert!(validate_config_key("under_score").is_err());
    }

    #[test]
    fn version_parsing() {
        assert!(parse_version("1.2.3").is_ok());
        assert_eq!(
            parse_version("1.2").unwrap_err().kind(),
            crate::error::PkgError::usage("").kind()
        );
    }
}
