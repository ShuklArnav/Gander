//! Error type and exit-code contract.
//!
//! | Code | Variant    | Meaning                                             |
//! |------|------------|-----------------------------------------------------|
//! | 0    | (success)  | command completed                                   |
//! | 2    | `Usage`    | bad arguments: invalid names, versions, keys, clap parse errors |
//! | 3    | `NotFound` | a requested package/repository/config key does not exist |
//! | 4    | `Failure`  | operation failed: conflicts, cycles, malformed data, I/O |

use std::fmt;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum PkgError {
    Usage(String),
    NotFound(String),
    Failure(String),
}

pub type Result<T, E = PkgError> = std::result::Result<T, E>;

impl PkgError {
    pub fn usage(msg: impl Into<String>) -> PkgError {
        PkgError::Usage(msg.into())
    }

    pub fn not_found(msg: impl Into<String>) -> PkgError {
        PkgError::NotFound(msg.into())
    }

    pub fn failure(msg: impl Into<String>) -> PkgError {
        PkgError::Failure(msg.into())
    }

    pub fn exit_code(&self) -> i32 {
        match self {
            PkgError::Usage(_) => 2,
            PkgError::NotFound(_) => 3,
            PkgError::Failure(_) => 4,
        }
    }

    pub fn kind(&self) -> &'static str {
        match self {
            PkgError::Usage(_) => "usage",
            PkgError::NotFound(_) => "not_found",
            PkgError::Failure(_) => "failure",
        }
    }

    pub fn message(&self) -> &str {
        match self {
            PkgError::Usage(m) | PkgError::NotFound(m) | PkgError::Failure(m) => m,
        }
    }
}

impl fmt::Display for PkgError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(self.message())
    }
}

impl std::error::Error for PkgError {}
