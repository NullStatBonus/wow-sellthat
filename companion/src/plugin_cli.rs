//! The `plugins` commands.
use crate::model::MarketSelection;
use crate::plugin::{Failure, Manifest};
use crate::plugins::{check, Store};
use anyhow::{ensure, Result};
use clap::Subcommand;
use serde_json::json;
use std::path::PathBuf;

#[derive(Subcommand)]
pub enum PluginAction {
    /// List the installed plugins and the folder they belong in.
    List,
    /// Check a plugin folder against the plugin spec. Never goes online and never writes prices.
    Check {
        folder: PathBuf,
        /// Also run the plugin with the recorded replies in this folder.
        #[arg(long)]
        replay: Option<PathBuf>,
        /// Market for the recorded run.
        #[arg(long, default_value = "forever:us:pve:alliance")]
        market: String,
    },
    /// Choose an installed plugin as the data source.
    Use {
        id: String,
        /// Allow the shown web hosts without a question.
        #[arg(long)]
        yes: bool,
    },
}

fn describe(m: &Manifest) -> String {
    format!(
        "{} {} ({})\n  Credit: {}\n  Link: {}\n  Web hosts: {}\n  Shortest interval: {} minutes",
        m.name, m.version, m.id, m.credit, m.home, m.hosts.join(", "), m.min_interval_minutes
    )
}

/// With `as_json`, a failure is printed as JSON and ends the program with exit code 1.
pub fn run(action: &PluginAction, as_json: bool) -> Result<()> {
    let result = Store::open().and_then(|s| act(&s, action, as_json));
    if let (true, Err(e)) = (as_json, &result) {
        let f = e.downcast_ref::<Failure>();
        println!("{}", json!({"ok": false, "code": f.map_or("companion_error", |f| &f.code), "message": f.map_or_else(|| format!("{e:#}"), |f| f.message.clone())}));
        std::process::exit(1);
    }
    result
}

fn act(store: &Store, action: &PluginAction, as_json: bool) -> Result<()> {
    match action {
        PluginAction::List => {
            let chosen = store.chosen_id()?;
            let list = store.list()?;
            if as_json {
                let all: Vec<_> = list
                    .iter()
                    .map(|(folder, p)| match p {
                        Ok(p) => json!({"ok": true, "id": folder, "name": p.manifest.name, "version": p.manifest.version, "hosts": p.manifest.hosts, "chosen": chosen.as_ref() == Some(folder)}),
                        Err(e) => json!({"ok": false, "id": folder, "message": format!("{e:#}")}),
                    })
                    .collect();
                println!("{}", json!({"ok": true, "folder": store.folder(), "plugins": all}));
                return Ok(());
            }
            println!("Plugins folder: {}", store.folder().display());
            if list.is_empty() {
                println!("No plugin is installed.");
            }
            for (folder, p) in &list {
                match p {
                    Ok(p) => println!("{}{}", describe(&p.manifest), if chosen.as_ref() == Some(folder) { "\n  In use" } else { "" }),
                    Err(e) => println!("{folder}: cannot be used. {e:#}"),
                }
            }
        }
        PluginAction::Check { folder, replay, market } => {
            let (m, recorded) = check(folder, &MarketSelection::parse_spec(market)?, replay.as_deref())?;
            if as_json {
                println!("{}", json!({"ok": true, "id": m.id, "version": m.version, "hosts": m.hosts, "run": recorded}));
                return Ok(());
            }
            println!("{}\nThe plugin matches the spec.", describe(&m));
            if let Some(r) = recorded {
                println!("Recorded run: {} items, {} rows, {} bad rows, {} requests", r["items"], r["rows"], r["bad_rows"], r["requests"]);
            }
        }
        PluginAction::Use { id, yes } => {
            let plugin = store.load(id)?;
            plugin.check()?;
            let m = &plugin.manifest;
            if !as_json {
                println!("{}", describe(m));
            }
            if !yes {
                ensure!(!as_json, "add --yes to allow the web hosts: {}", m.hosts.join(", "));
                println!("Allow this plugin to use these web hosts? [y/N]");
                let mut answer = String::new();
                std::io::stdin().read_line(&mut answer)?;
                if !matches!(answer.trim().to_ascii_lowercase().as_str(), "y" | "yes") {
                    println!("Nothing changed.");
                    return Ok(());
                }
            }
            store.choose(m)?;
            if as_json {
                println!("{}", json!({"ok": true, "id": m.id, "hosts": m.hosts}));
            } else {
                println!("{} is now the data source.", m.name);
            }
        }
    }
    Ok(())
}
