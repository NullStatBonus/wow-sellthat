//! The Data Source card: which plugin is in use, what it may reach and what the player must do next.
use super::CompanionApp;
use crate::model::now_unix;
use crate::plugin::Manifest;
use crate::plugins::{Status, Store};
use crate::syncable_markets;
use eframe::egui::{self, Color32, RichText, Ui};

const MUTED: Color32 = Color32::from_rgb(160, 156, 148);
const WARN: Color32 = Color32::from_rgb(243, 223, 176);
const BAD: Color32 = Color32::from_rgb(255, 184, 168);

impl CompanionApp {
    /// Reads the plugins folder and the saved choice again.
    pub(super) fn look_again(&mut self) {
        self.view = Store::open().and_then(|s| s.view()).map_err(|e| format!("{e:#}"));
        if let Ok(v) = &self.view {
            if !self.picked.as_ref().is_some_and(|p| v.installed.iter().any(|(id, _)| id == p)) {
                self.picked = v.chosen_id().map(str::to_owned);
            }
        }
        self.look_at_refresh();
    }

    pub(super) fn status(&self) -> Status {
        match &self.view {
            Ok(v) => v.status(self.picked.as_deref(), syncable_markets(self.cfg.all_markets()).is_ok(), now_unix()),
            Err(e) => Status::Broken(e.clone()),
        }
    }

    /// The allowed plugin.
    pub(super) fn in_use(&self) -> Option<&Manifest> {
        let id = self.picked.as_deref()?;
        matches!(self.status(), Status::Ready | Status::Wait(_) | Status::OtherGame).then(|| self.view.as_ref().ok()?.manifest(id))?
    }

    /// Why no sync can start now.
    pub(super) fn not_ready(&self) -> Option<String> {
        if self.refresh.as_ref().is_ok_and(|r| r.is_running(now_unix())) {
            return Some("Refresh is running".into());
        }
        Some(match self.status() {
            Status::Ready => return None,
            Status::NoPlugin => "No data source".into(),
            Status::Choose => "Choose a data source".into(),
            Status::Broken(_) => "Plugin cannot be used".into(),
            Status::Review => "Allow the plugin first".into(),
            Status::Changed(_) => "Allow the new hosts first".into(),
            Status::OtherGame => "No Classic Era data".into(),
            Status::Wait(m) => format!("Next sync in {m} min"),
        })
    }

    fn allow(&mut self, m: &Manifest) {
        self.last_error = Store::open().and_then(|s| s.choose(m)).err().map(|e| format!("{e:#}"));
        self.look_again();
    }

    pub(super) fn source_card(&mut self, ui: &mut Ui) {
        let status = self.status();
        ui.horizontal_wrapped(|ui| {
            if status != Status::NoPlugin {
                let names: Vec<(String, String)> = self.view.iter().flat_map(|v| &v.installed)
                    .map(|(id, m)| (id.clone(), m.as_ref().map_or(id.clone(), |m| m.name.clone()))).collect();
                let shown = names.iter().find(|(id, _)| Some(id) == self.picked.as_ref()).map_or("Choose a plugin...", |(_, n)| n);
                egui::ComboBox::from_id_salt("plugin").selected_text(shown).show_ui(ui, |ui| {
                    for (id, name) in &names {
                        if ui.selectable_label(self.picked.as_ref() == Some(id), name).clicked() {
                            self.picked = Some(id.clone());
                            self.last_error = None;
                        }
                    }
                });
            }
            if ui.button("Open plugins folder").clicked() {
                if let Err(e) = open_folder() {
                    self.last_error = Some(format!("{e:#}"));
                }
            }
            if ui.button("Look again").on_hover_text("Read the plugins folder again").clicked() {
                self.look_again();
            }
        });
        ui.add_space(4.0);
        match &status {
            Status::NoPlugin => {
                ui.label("No data source plugin is installed.");
                ui.label(RichText::new("A plugin tells the Companion where to read auction prices. Put its folder in the plugins folder, then select Look again. Prices already in the game stay.").color(MUTED));
            }
            Status::Choose => {
                ui.label(RichText::new("Choose a plugin to see its web hosts. Nothing goes online until you allow it.").color(MUTED));
            }
            Status::Broken(e) => {
                ui.label(RichText::new(format!("This plugin cannot be used. {e}")).color(BAD));
                ui.label(RichText::new("Ask the plugin author for a corrected version.").color(MUTED));
            }
            _ => {}
        }
        let shown = self.picked.as_deref().and_then(|id| self.view.as_ref().ok()?.manifest(id)).cloned();
        if let Some(m) = shown {
            egui::Grid::new("plugin_info").num_columns(2).spacing([12.0, 3.0]).show(ui, |ui| {
                let name = |ui: &mut Ui, s: &str| ui.label(RichText::new(s).color(MUTED));
                name(ui, "Version");
                ui.label(&m.version);
                ui.end_row();
                name(ui, "Credit");
                ui.hyperlink_to(&m.credit, &m.home);
                ui.end_row();
                name(ui, "Web hosts");
                ui.vertical(|ui| {
                    for h in &m.hosts {
                        match &status {
                            Status::Changed(new) if new.contains(h) => ui.label(RichText::new(format!("{h} (new)")).strong()),
                            _ => ui.label(h),
                        };
                    }
                });
                ui.end_row();
                name(ui, "Syncs");
                ui.label(format!("At most one each {} minutes", m.min_interval_minutes));
                ui.end_row();
            });
            ui.add_space(4.0);
            match &status {
                Status::Review => {
                    ui.label("This plugin can read only from the web hosts above. It cannot read your files.");
                    ui.horizontal(|ui| {
                        if ui.button("Allow and use").clicked() {
                            self.allow(&m);
                        }
                        if ui.button("Cancel").clicked() {
                            self.picked = None;
                            self.look_again();
                        }
                    });
                }
                Status::Changed(_) => {
                    ui.label(RichText::new("This plugin changed its web hosts. Syncs are off until you allow them.").color(WARN));
                    if ui.button("Allow new hosts").clicked() {
                        self.allow(&m);
                    }
                }
                Status::OtherGame => {
                    ui.label(RichText::new(format!("{} has no Classic Era data. Choose WoW Forever.", m.name)).color(WARN));
                }
                _ => {}
            }
        }
        if let Some(e) = &self.last_error {
            ui.label(RichText::new(e).color(BAD));
        }
    }
}

fn open_folder() -> anyhow::Result<()> {
    let dir = Store::open()?.folder();
    std::fs::create_dir_all(&dir)?;
    let program = if cfg!(target_os = "macos") { "open" } else if cfg!(windows) { "explorer" } else { "xdg-open" };
    std::process::Command::new(program).arg(&dir).spawn()?;
    Ok(())
}
