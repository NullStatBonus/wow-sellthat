//! The Background Refresh card.
use super::{theme::Theme, CompanionApp};
use crate::model::now_unix;
use crate::plugins::{Status, Store};
use crate::refresh::{Refresh, State};
use crate::schedule;
use eframe::egui::{self, RichText, Ui};
use std::time::{Duration, Instant};

const CHOICES: [(u64, &str); 6] = [(15, "15 min"), (30, "30 min"), (60, "1 hour"), (120, "2 hours"), (240, "4 hours"), (720, "12 hours")];
/// Three missed checks.
const SILENT: Duration = Duration::from_secs(30 * 60);

fn duration(minutes: u64) -> String {
    match minutes {
        0..60 => format!("{minutes} min"),
        60..2880 => format!("{} h {:02} min", minutes / 60, minutes % 60),
        _ => format!("{} days", minutes / 1440),
    }
}

fn settings_place() -> &'static str {
    if cfg!(target_os = "macos") {
        "System Settings > General > Login Items & Extensions"
    } else if cfg!(windows) {
        "Task Scheduler, SellThat Companion Refresh"
    } else {
        "systemctl --user status sellthat-companion.timer"
    }
}

impl CompanionApp {
    pub(super) fn look_at_refresh(&mut self) {
        self.refresh = Refresh::open().and_then(|r| r.state()).map_err(|e| format!("{e:#}"));
        self.last_look = Instant::now();
        if let Ok(s) = &self.refresh {
            if s.last_check != self.seen_check.0 {
                self.seen_check = (s.last_check, Instant::now());
            }
        }
    }

    pub(super) fn repair_job(&mut self) {
        let repaired = Store::open().and_then(|s| Refresh::open()?.repair(&s, &std::env::current_exe()?, schedule::registered, schedule::register));
        self.refresh_error = repaired.err().map(|e| format!("{e:#}"));
    }

    fn set_refresh(&mut self, on: bool) {
        let done = Store::open().and_then(|s| {
            let r = Refresh::open()?;
            if on { r.turn_on(&s, &std::env::current_exe()?, schedule::register) } else { r.turn_off(schedule::unregister) }
        });
        self.refresh_error = done.err().map(|e| format!("{e:#}"));
        self.seen_check.1 = Instant::now();
        self.look_at_refresh();
    }

    pub(super) fn background_card(&mut self, ui: &mut Ui) {
        let theme = Theme::of(&self.cfg.theme);
        let state = match &self.refresh {
            Ok(s) => s.clone(),
            Err(e) => {
                ui.label(RichText::new(e).color(theme.error));
                return;
            }
        };
        let source = self.in_use().cloned();
        let shortest = source.as_ref().map_or(0, |m| m.min_interval_minutes);
        let every = state.every().max(shortest);
        ui.horizontal_wrapped(|ui| {
            let mut on = state.on;
            // Off must always work.
            if ui.add_enabled(on || source.is_some(), egui::Checkbox::new(&mut on, "Refresh prices in the background, every")).changed() {
                self.set_refresh(on);
            }
            let shown = CHOICES.iter().find(|(m, _)| *m == every).map_or_else(|| duration(every), |(_, name)| name.to_string());
            ui.add_enabled_ui(source.is_some(), |ui| {
                egui::ComboBox::from_id_salt("refresh_every").width(84.0).selected_text(shown).show_ui(ui, |ui| {
                    for (minutes, name) in CHOICES {
                        if ui.add_enabled(minutes >= shortest, egui::SelectableLabel::new(minutes == every, name)).clicked() {
                            let saved = Refresh::open().and_then(|r| r.update(|s| s.every_minutes = Some(minutes)));
                            self.refresh_error = saved.err().map(|e| format!("{e:#}"));
                            self.look_at_refresh();
                        }
                    }
                });
            });
        });
        ui.add_space(4.0);
        if state.on {
            self.refresh_facts(ui, &state, every);
        } else if source.is_none() {
            ui.label(RichText::new("Choose a data source first.").color(theme.muted));
        } else {
            ui.label(RichText::new("Works with this window closed and after a restart. Nothing else keeps running: your computer starts a short check every 10 minutes.").color(theme.muted));
        }
        if let Some(e) = &self.refresh_error {
            ui.label(RichText::new(e).color(theme.error));
        }
        ui.label(RichText::new("New prices load in the game at login or after /reload.").small().color(theme.muted));
    }

    fn refresh_facts(&mut self, ui: &mut Ui, state: &State, every: u64) {
        let theme = Theme::of(&self.cfg.theme);
        let now = now_unix();
        let silent = self.seen_check.1.elapsed() > SILENT;
        let next = match (self.status(), self.in_use()) {
            (Status::Changed(_), _) => "after you allow the new web hosts".into(),
            (_, None) => "after you choose a data source".into(),
            _ if state.is_running(now) => "running now".into(),
            _ if silent => "unknown".into(),
            (_, Some(m)) => match self.view.as_ref().map_or(0, |v| v.refresh_wait(m, every, now)) {
                0 => "within 10 min".into(),
                minutes => format!("in {}", duration(minutes)),
            },
        };
        let last = state.last_good.as_ref().map_or("None yet".into(), |g| format!("{} ago · {} items", duration(now.saturating_sub(g.at) / 60), g.items));
        egui::Grid::new("refresh_info").num_columns(2).spacing([12.0, 3.0]).show(ui, |ui| {
            for (name, text) in [("Last refresh", last), ("Next refresh", next)] {
                ui.label(RichText::new(name).color(theme.muted));
                ui.label(text);
                ui.end_row();
            }
        });
        if let Some(p) = &state.problem {
            ui.label(RichText::new(format!("The refresh {} ago failed: {}", duration(now.saturating_sub(p.at) / 60), p.text)).color(theme.error));
        }
        if silent {
            ui.label(RichText::new(format!("Your computer does not run the refresh. Check that SellThat Companion is allowed: {}.", settings_place())).color(theme.error));
            if ui.button("Set up again").clicked() {
                self.set_refresh(true);
            }
        }
    }
}
