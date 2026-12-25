//! `pkg config get|set|unset`

use serde_json::json;

use crate::cli::ConfigAction;
use crate::error::{PkgError, Result};
use crate::model::validate_config_key;
use crate::output::{Outcome, Output};
use crate::store::Store;

pub fn run(store: &Store, out: &Output, action: &ConfigAction, dry_run: bool) -> Result<Outcome> {
    match action {
        ConfigAction::Get { key } => {
            validate_config_key(key)?;
            let values = store.load_config()?;
            match values.get(key) {
                Some(value) => Ok(Outcome::new(
                    json!({ "key": key, "value": value }),
                    vec![value.clone()],
                )),
                None => Err(PkgError::not_found(format!(
                    "configuration key '{key}' is not set"
                ))),
            }
        }
        ConfigAction::Set { key, value } => {
            validate_config_key(key)?;
            let mut values = store.load_config()?;
            if !dry_run {
                values.insert(key.clone(), value.clone());
                store.ensure_root()?;
                store.save_config(&values)?;
                out.diag("wrote config.json");
            }
            let verb = if dry_run { "would set" } else { "set" };
            Ok(Outcome::new(
                json!({ "key": key, "value": value, "dry_run": dry_run }),
                vec![format!("{verb} {key} = {value}")],
            ))
        }
        ConfigAction::Unset { key } => {
            validate_config_key(key)?;
            let mut values = store.load_config()?;
            if !values.contains_key(key) {
                return Err(PkgError::not_found(format!(
                    "configuration key '{key}' is not set"
                )));
            }
            if !dry_run {
                values.remove(key);
                store.ensure_root()?;
                store.save_config(&values)?;
                out.diag("wrote config.json");
            }
            let verb = if dry_run { "would unset" } else { "unset" };
            Ok(Outcome::new(
                json!({ "key": key, "dry_run": dry_run }),
                vec![format!("{verb} {key}")],
            ))
        }
    }
}
