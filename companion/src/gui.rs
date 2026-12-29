mod background;
mod source;
mod theme;

use crate::aggregate::{normalize_and_aggregate, MAX_HISTORY_DAYS};
use crate::finance_export::{export_finance_files, ExportFormat, ExportKind};
use crate::model::{now_unix, Faction, Flavor, Region, Ruleset, SourceReport};
use crate::paths::{
    check_addons_folder, detect_default_saved_vars, load_config, resolve_output_path, save_config, switch_output_flavor,
    AppConfig,
};
use crate::plugins::{begin_sync, fetch, View};
use crate::refresh::{Refresh, State};
use crate::{syncable_markets, write_datasets, NO_CLASSIC_ERA};
use anyhow::Result;
use eframe::egui::{self, RichText, Rounding, Stroke, Vec2};
use theme::Theme;
use std::path::PathBuf;
use std::sync::mpsc::{self, Receiver};
use std::thread;
use std::time::{Duration, Instant};

const MAX_LOG_LINES: usize = 500;

enum SyncMsg {
    Log(String),
    Done {
        sources: Vec<SourceReport>,
        markets: usize,
        items: usize,
        bytes: usize,
        dest: String,
    },
    Error(String),
}

enum ExportMsg {
    Done(String),
    Error(String),
}

pub struct CompanionApp {
    cfg: AppConfig,
    syncing: bool,
    rx: Option<Receiver<SyncMsg>>,
    exporting: bool,
    export_rx: Option<Receiver<ExportMsg>>,
    logs: Vec<String>,
    last_sources: Vec<SourceReport>,
    last_summary: Option<String>,
    export_format: ExportFormat,
    export_status: Option<String>,
    config_dirty: bool,
    /// The theme that the window shows now.
    shown_theme: Option<Theme>,
    /// The installed plugins, or why they cannot be read.
    view: std::result::Result<View, String>,
    /// The plugin selected in the list. The player may not have allowed it yet.
    picked: Option<String>,
    last_error: Option<String>,
    /// The background refresh, or why its state cannot be read.
    refresh: std::result::Result<State, String>,
    refresh_error: Option<String>,
    last_look: Instant,
    /// The newest check of the job, and when this window first saw it.
    seen_check: (Option<u64>, Instant),
}

impl CompanionApp {
    pub fn new() -> Self {
        let mut cfg = load_config();
        if cfg.saved_vars_path.is_none() {
            cfg.saved_vars_path = detect_default_saved_vars(&cfg.output_path, cfg.market.flavor);
        }
        let mut app = Self {
            cfg,
            syncing: false,
            rx: None,
            exporting: false,
            export_rx: None,
            logs: Vec::new(),
            last_sources: Vec::new(),
            last_summary: None,
            export_format: ExportFormat::Csv,
            export_status: None,
            config_dirty: false,
            shown_theme: None,
            view: Err(String::new()),
            picked: None,
            last_error: None,
            refresh: Err(String::new()),
            refresh_error: None,
            last_look: Instant::now(),
            seen_check: (None, Instant::now()),
        };
        app.repair_job();
        app.look_again();
        app
    }

    fn push_log(&mut self, line: String) {
        self.logs.push(line);
        if self.logs.len() > MAX_LOG_LINES {
            let excess = self.logs.len() - MAX_LOG_LINES;
            self.logs.drain(0..excess);
        }
    }

    fn start_sync(&mut self) {
        if self.syncing {
            return;
        }
        save_config(&self.cfg);
        self.config_dirty = false;
        self.look_again();
        if let Some(why) = self.not_ready() {
            self.push_log(format!("No sync: {why}."));
            return;
        }
        let (markets, skipped_classic) = match syncable_markets(self.cfg.all_markets()) {
            Ok(m) => m,
            Err(e) => {
                self.push_log(e.to_string());
                return;
            }
        };
        let dest = resolve_output_path(&self.cfg.output_path, Flavor::Forever);

        let (tx, rx) = mpsc::channel();
        self.rx = Some(rx);
        self.syncing = true;
        self.logs.clear();
        self.last_error = None;
        if skipped_classic > 0 {
            self.logs.push(format!(
                "Skipping {skipped_classic} Classic Era market(s). {NO_CLASSIC_ERA}"
            ));
        }
        self.logs.push(format!(
            "Starting sync for {} market profile(s)...",
            markets.len()
        ));

        thread::spawn(move || {
            let now = now_unix();
            let source = match check_addons_folder(&dest).and_then(|()| begin_sync(now)) {
                Ok(s) => s,
                Err(e) => {
                    let _ = tx.send(SyncMsg::Error(format!("{e:#}")));
                    return;
                }
            };
            let mut datasets = Vec::with_capacity(markets.len());
            let mut all_reports = Vec::new();

            for (idx, market) in markets.iter().enumerate() {
                let _ = tx.send(SyncMsg::Log(format!(
                    "[{}/{}] Syncing {}...",
                    idx + 1,
                    markets.len(),
                    market.display_label()
                )));
                let tx_log = tx.clone();
                let (reports, obs) = fetch(&source, market, now, move |line| {
                    let _ = tx_log.send(SyncMsg::Log(line));
                });
                let _ = tx.send(SyncMsg::Log(format!(
                    "  Normalizing {} raw observations for {}...",
                    obs.len(),
                    market.market_key()
                )));
                let ds = normalize_and_aggregate(
                    now,
                    market.clone(),
                    reports.clone(),
                    &obs,
                    MAX_HISTORY_DAYS,
                );
                all_reports.extend(reports);
                datasets.push(ds);
            }

            let total_items: usize = datasets.iter().map(|d| d.items.len()).sum();
            let market_count = datasets.len();
            // Saves the wait for the next sync before the window reads it.
            drop(source);

            match write_datasets(now, datasets, &dest, skipped_classic) {
                Ok((bytes, path)) => {
                    let _ = Refresh::open().and_then(|r| r.note_good(now, total_items));
                    let _ = tx.send(SyncMsg::Done {
                        sources: all_reports,
                        markets: market_count,
                        items: total_items,
                        bytes,
                        dest: path.display().to_string(),
                    });
                }
                Err(e) => {
                    let _ = tx.send(SyncMsg::Error(format!("{e:#}")));
                }
            }
        });
    }

    fn poll_sync(&mut self) {
        let mut finished = false;
        let mut pending = Vec::new();
        if let Some(rx) = &self.rx {
            while let Ok(msg) = rx.try_recv() {
                pending.push(msg);
            }
        }
        for msg in pending {
            match msg {
                SyncMsg::Log(line) => self.push_log(line),
                SyncMsg::Done {
                    sources,
                    markets,
                    items,
                    bytes,
                    dest,
                } => {
                    self.last_sources = sources;
                    self.last_summary = Some(format!(
                        "Wrote {} market(s), {} items ({:.1} KB) → {}",
                        markets,
                        items,
                        bytes as f64 / 1024.0,
                        dest
                    ));
                    self.push_log(
                        "Sync complete! Type /reload in World of Warcraft to load the new prices."
                            .into(),
                    );
                    finished = true;
                }
                SyncMsg::Error(e) => {
                    self.push_log(format!("ERROR: {e}"));
                    self.last_error = Some(format!("The last sync failed: {e}"));
                    finished = true;
                }
            }
        }
        if finished {
            self.syncing = false;
            self.rx = None;
            self.look_again();
        }
    }

    fn poll_export(&mut self) {
        let mut done_msg = None;
        if let Some(rx) = &self.export_rx {
            if let Ok(msg) = rx.try_recv() {
                done_msg = Some(msg);
            }
        }
        if let Some(msg) = done_msg {
            self.exporting = false;
            self.export_rx = None;
            match msg {
                ExportMsg::Done(s) | ExportMsg::Error(s) => {
                    self.push_log(s.clone());
                    self.export_status = Some(s);
                }
            }
        }
    }

    fn run_finance_export(&mut self) {
        if self.exporting {
            return;
        }
        let Some(sv_path) = self.cfg.saved_vars_path.clone().filter(|p| p.is_file()) else {
            self.export_status = Some("Select a valid SavedVariables/SellThat.lua file first.".into());
            return;
        };
        let Some(out_dir) = rfd::FileDialog::new().pick_folder() else {
            return;
        };
        save_config(&self.cfg);
        self.config_dirty = false;
        let fmt = self.export_format;
        let (tx, rx) = mpsc::channel();
        self.export_rx = Some(rx);
        self.exporting = true;
        self.export_status = Some("Exporting SavedVariables...".into());
        thread::spawn(move || {
            match export_finance_files(&sv_path, &out_dir, fmt, ExportKind::All) {
                Ok(summary) => {
                    let msg = format!(
                        "Exported {} ledger rows and {} daily gold rows ({}) → {}",
                        summary.ledger_rows,
                        summary.gold_rows,
                        fmt.ext().to_uppercase(),
                        out_dir.display()
                    );
                    let _ = tx.send(ExportMsg::Done(msg));
                }
                Err(e) => {
                    let _ = tx.send(ExportMsg::Error(format!("Export failed: {e}")));
                }
            }
        });
    }
}

impl eframe::App for CompanionApp {
    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        if self.config_dirty {
            save_config(&self.cfg);
            self.config_dirty = false;
        }
    }

    fn update(&mut self, ctx: &egui::Context, _frame: &mut eframe::Frame) {
        self.poll_sync();
        self.poll_export();
        if self.syncing || self.exporting {
            ctx.request_repaint_after(Duration::from_millis(120));
        }

        // The job can change the state while this window is open.
        if !self.syncing && self.last_look.elapsed() > Duration::from_secs(10) {
            self.look_again();
        }
        ctx.request_repaint_after(Duration::from_secs(20));

        let prev_flavor = self.cfg.market.flavor;
        let prev_market = self.cfg.market.clone();
        let prev_output = self.cfg.output_path.clone();
        let prev_sv = self.cfg.saved_vars_path.clone();

        let theme = Theme::of(&self.cfg.theme);
        if self.shown_theme != Some(theme) {
            theme.show(ctx);
            self.shown_theme = Some(theme);
        }
        let (gold, muted, green) = (theme.heading, theme.muted, theme.success);

        egui::TopBottomPanel::top("header").show(ctx, |ui| {
            ui.add_space(6.0);
            ui.horizontal(|ui| {
                ui.label(
                    RichText::new("SellThat Companion")
                        .size(19.0)
                        .strong()
                        .color(gold),
                );
                ui.label(
                    RichText::new(format!(
                        "v{}",
                        env!("CARGO_PKG_VERSION")
                    ))
                    .size(12.0)
                    .color(muted),
                );
                ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                    let btn = egui::Button::new(
                        RichText::new(if self.syncing { "Syncing..." } else { "Sync Now" })
                            .strong()
                            .color(theme.command_ink()),
                    )
                    .fill(theme.command)
                    .min_size(Vec2::new(112.0, 28.0));
                    let why = self.not_ready();
                    if ui.add_enabled(!self.syncing && why.is_none(), btn).clicked() {
                        self.start_sync();
                    }
                    if let (Some(why), false) = (why, self.syncing) {
                        ui.add(egui::Label::new(RichText::new(why).small().color(muted)).truncate());
                    }
                });
            });
            ui.add_space(6.0);
        });

        egui::TopBottomPanel::bottom("attribution").show(ctx, |ui| {
            ui.add_space(4.0);
            ui.horizontal_wrapped(|ui| {
                match self.in_use() {
                    Some(m) => {
                        ui.label(RichText::new("Attribution:").small().strong().color(gold));
                        ui.hyperlink_to(&m.credit, &m.home);
                    }
                    None => { ui.label(RichText::new("No data source in use").small().color(muted)); }
                }
            });
            ui.add_space(4.0);
        });

        egui::CentralPanel::default().show(ctx, |ui| {
            egui::ScrollArea::vertical().show(ui, |ui| {
                // Market Selection & Multi-Market Profiles Card
                egui::Frame::none()
                    .fill(theme.row)
                    .stroke(Stroke::new(
                        1.0_f32,
                        theme.selection,
                    ))
                    .rounding(Rounding::same(6.0))
                    .inner_margin(12.0)
                    .show(ui, |ui| {
                        ui.set_min_width(ui.available_width());
                        ui.label(
                            RichText::new("TARGET MARKET & ALT PROFILES")
                                .small()
                                .strong()
                                .color(gold),
                        );
                        ui.add_space(6.0);
                        egui::Grid::new("market_grid")
                            .num_columns(4)
                            .spacing([12.0, 8.0])
                            .show(ui, |ui| {
                                ui.label("Game Flavor");
                                egui::ComboBox::from_id_salt("flavor")
                                    .selected_text(self.cfg.market.flavor.label())
                                    .show_ui(ui, |ui| {
                                        ui.selectable_value(
                                            &mut self.cfg.market.flavor,
                                            Flavor::Forever,
                                            "WoW Forever",
                                        );
                                        ui.selectable_value(
                                            &mut self.cfg.market.flavor,
                                            Flavor::ClassicEra,
                                            "Classic Era",
                                        );
                                    });

                                ui.label("Region");
                                egui::ComboBox::from_id_salt("region")
                                    .selected_text(self.cfg.market.region.label())
                                    .show_ui(ui, |ui| {
                                        ui.selectable_value(
                                            &mut self.cfg.market.region,
                                            Region::Us,
                                            "US",
                                        );
                                        ui.selectable_value(
                                            &mut self.cfg.market.region,
                                            Region::Eu,
                                            "EU",
                                        );
                                    });
                                ui.end_row();

                                if self.cfg.market.flavor == Flavor::Forever {
                                    ui.label("Playstyle");
                                    egui::ComboBox::from_id_salt("ruleset")
                                        .selected_text(self.cfg.market.ruleset.label())
                                        .show_ui(ui, |ui| {
                                            ui.selectable_value(
                                                &mut self.cfg.market.ruleset,
                                                Ruleset::Pve,
                                                "PvE",
                                            );
                                            ui.selectable_value(
                                                &mut self.cfg.market.ruleset,
                                                Ruleset::Pvp,
                                                "PvP",
                                            );
                                            ui.selectable_value(
                                                &mut self.cfg.market.ruleset,
                                                Ruleset::Rp,
                                                "Roleplay",
                                            );
                                            ui.selectable_value(
                                                &mut self.cfg.market.ruleset,
                                                Ruleset::Rppvp,
                                                "Roleplay PvP",
                                            );
                                        });
                                }

                                ui.label("Faction");
                                egui::ComboBox::from_id_salt("faction")
                                    .selected_text(self.cfg.market.faction.label())
                                    .show_ui(ui, |ui| {
                                        ui.selectable_value(
                                            &mut self.cfg.market.faction,
                                            Faction::Alliance,
                                            "Alliance",
                                        );
                                        ui.selectable_value(
                                            &mut self.cfg.market.faction,
                                            Faction::Horde,
                                            "Horde",
                                        );
                                        ui.selectable_value(
                                            &mut self.cfg.market.faction,
                                            Faction::Neutral,
                                            "Neutral (Blackwater)",
                                        );
                                    });
                                ui.end_row();
                            });

                        ui.add_space(6.0);
                        ui.horizontal(|ui| {
                            if ui
                                .button("+ Add as extra alt profile")
                                .on_hover_text("Sync multiple Forever rulesets or factions into one OutsidePrices.lua")
                                .clicked()
                            {
                                let key = self.cfg.market.market_key();
                                if !self
                                    .cfg
                                    .extra_markets
                                    .iter()
                                    .any(|m| m.market_key() == key)
                                {
                                    self.cfg.extra_markets.push(self.cfg.market.clone());
                                    save_config(&self.cfg);
                                }
                            }
                            if !self.cfg.extra_markets.is_empty() {
                                ui.label(
                                    RichText::new(format!(
                                        "{} market profile(s) total",
                                        self.cfg.all_markets().len()
                                    ))
                                    .small()
                                    .color(muted),
                                );
                            }
                        });

                        if !self.cfg.extra_markets.is_empty() {
                            ui.add_space(4.0);
                            let mut remove_idx: Option<usize> = None;
                            for (i, m) in self.cfg.extra_markets.iter().enumerate() {
                                ui.horizontal(|ui| {
                                    ui.label(
                                        RichText::new(format!(
                                            "• {} ({})",
                                            m.display_label(),
                                            m.market_key()
                                        ))
                                        .small()
                                        .color(muted),
                                    );
                                    if ui.small_button("Remove").clicked() {
                                        remove_idx = Some(i);
                                    }
                                });
                            }
                            if let Some(i) = remove_idx {
                                self.cfg.extra_markets.remove(i);
                                save_config(&self.cfg);
                            }
                        }

                        ui.add_space(8.0);
                        ui.horizontal(|ui| {
                            ui.label("Interface/AddOns folder:");
                            let mut display_dir = self
                                .cfg
                                .output_path
                                .parent()
                                .filter(|p| !p.as_os_str().is_empty())
                                .unwrap_or(self.cfg.output_path.as_path());
                            if display_dir
                                .file_name()
                                .and_then(|n| n.to_str())
                                .map(|n| n.eq_ignore_ascii_case("SellThat_Data"))
                                .unwrap_or(false)
                            {
                                if let Some(addons_dir) = display_dir.parent() {
                                    display_dir = addons_dir;
                                }
                            }
                            let mut path_str = display_dir.display().to_string();
                            if ui
                                .add_sized([(ui.available_width() - 75.0).min(360.0), 22.0], egui::TextEdit::singleline(&mut path_str))
                                .changed()
                            {
                                self.cfg.output_path =
                                    resolve_output_path(&PathBuf::from(path_str), self.cfg.market.flavor);
                            }
                            if ui.button("Browse...").clicked() {
                                if let Some(folder) = rfd::FileDialog::new().pick_folder() {
                                    self.cfg.output_path =
                                        resolve_output_path(&folder, self.cfg.market.flavor);
                                    save_config(&self.cfg);
                                }
                            }
                        });

                    });

                ui.add_space(10.0);

                // Sources Card
                egui::Frame::none()
                    .fill(theme.row)
                    .stroke(Stroke::new(
                        1.0_f32,
                        theme.edge,
                    ))
                    .rounding(Rounding::same(6.0))
                    .inner_margin(12.0)
                    .show(ui, |ui| {
                        ui.set_min_width(ui.available_width());
                        ui.label(RichText::new("DATA SOURCE").small().strong().color(gold));
                        ui.add_space(6.0);
                        self.source_card(ui);
                    });

                ui.add_space(10.0);

                egui::Frame::none()
                    .fill(theme.row)
                    .stroke(Stroke::new(1.0_f32, theme.edge))
                    .rounding(Rounding::same(6.0))
                    .inner_margin(12.0)
                    .show(ui, |ui| {
                        ui.set_min_width(ui.available_width());
                        ui.label(RichText::new("BACKGROUND REFRESH").small().strong().color(gold));
                        ui.add_space(6.0);
                        self.background_card(ui);
                    });

                ui.add_space(10.0);

                // Finance CSV / TSV Export Card
                egui::Frame::none()
                    .fill(theme.row)
                    .stroke(Stroke::new(
                        1.0_f32,
                        theme.edge,
                    ))
                    .rounding(Rounding::same(6.0))
                    .inner_margin(12.0)
                    .show(ui, |ui| {
                        ui.set_min_width(ui.available_width());
                        ui.label(
                            RichText::new("FINANCE EXPORT (SAVEDVARIABLES TO CSV / TSV)")
                                .small()
                                .strong()
                                .color(gold),
                        );
                        ui.add_space(6.0);
                        ui.horizontal(|ui| {
                            ui.label("SellThat.lua:");
                            let mut sv_str = self
                                .cfg
                                .saved_vars_path
                                .as_ref()
                                .map(|p| p.display().to_string())
                                .unwrap_or_default();
                            if ui
                                .add_sized([(ui.available_width() - 75.0).min(370.0), 22.0], egui::TextEdit::singleline(&mut sv_str))
                                .changed()
                            {
                                self.cfg.saved_vars_path = if sv_str.trim().is_empty() {
                                    None
                                } else {
                                    Some(PathBuf::from(sv_str))
                                };
                            }
                            if ui.button("Browse...").clicked() {
                                if let Some(file) = rfd::FileDialog::new()
                                    .add_filter("Lua SavedVariables", &["lua"])
                                    .pick_file()
                                {
                                    self.cfg.saved_vars_path = Some(file);
                                    save_config(&self.cfg);
                                }
                            }
                        });
                        ui.add_space(6.0);
                        ui.horizontal(|ui| {
                            ui.label("Format:");
                            egui::ComboBox::from_id_salt("export_fmt")
                                .width(100.0)
                                .selected_text(self.export_format.label())
                                .show_ui(ui, |ui| {
                                    ui.selectable_value(
                                        &mut self.export_format,
                                        ExportFormat::Csv,
                                        ExportFormat::Csv.label(),
                                    );
                                    ui.selectable_value(
                                        &mut self.export_format,
                                        ExportFormat::Tsv,
                                        ExportFormat::Tsv.label(),
                                    );
                                });
                            if ui
                                .add_enabled(
                                    !self.exporting,
                                    egui::Button::new(if self.exporting {
                                        "Exporting..."
                                    } else {
                                        "Export Ledger & Gold..."
                                    }),
                                )
                                .clicked()
                            {
                                self.run_finance_export();
                            }
                        });
                        if let Some(status) = &self.export_status {
                            ui.add_space(4.0);
                            ui.label(RichText::new(status).small().color(green));
                        }
                    });

                if let Some(summary) = &self.last_summary {
                    ui.add_space(10.0);
                    egui::Frame::none()
                        .fill(theme::mix(theme.surface, theme.success, 0.12))
                        .stroke(Stroke::new(1.0_f32, green))
                        .rounding(Rounding::same(6.0))
                        .inner_margin(10.0)
                        .show(ui, |ui| {
                            ui.label(RichText::new(summary).color(green).strong());
                        });
                }

                if !self.last_sources.is_empty() {
                    ui.add_space(10.0);
                    ui.label(
                        RichText::new("SOURCE RESULTS & ATTRIBUTION")
                            .small()
                            .strong()
                            .color(gold),
                    );
                    for s in &self.last_sources {
                        ui.horizontal(|ui| {
                            ui.label(RichText::new(&s.name).strong());
                            ui.label(RichText::new(&s.status).color(muted));
                            if !s.url.is_empty() {
                                ui.hyperlink_to(&s.credit, &s.url);
                            }
                        });
                    }
                }

                ui.add_space(10.0);
                ui.horizontal(|ui| {
                    ui.label("Theme");
                    let before = self.cfg.theme.clone();
                    egui::ComboBox::from_id_salt("theme").selected_text(theme::title(&before)).show_ui(ui, |ui| {
                        for (id, title) in [(theme::CLASSIC, "LTT Classic")].into_iter().chain(theme::THEMES.map(|t| (t.0, t.1))) {
                            ui.selectable_value(&mut self.cfg.theme, id.to_owned(), title);
                        }
                    });
                    if self.cfg.theme != before {
                        save_config(&self.cfg);
                    }
                });

                ui.add_space(10.0);
                ui.label(RichText::new("SYNC LOG").small().strong().color(gold));
                egui::Frame::none()
                    .fill(theme.row)
                    .rounding(Rounding::same(5.0))
                    .inner_margin(8.0)
                    .show(ui, |ui| {
                        for line in &self.logs {
                            ui.label(RichText::new(line).monospace().size(11.5).color(muted));
                        }
                    });
            });
        });

        if self.cfg.market.flavor != prev_flavor {
            self.cfg.output_path =
                switch_output_flavor(&self.cfg.output_path, self.cfg.market.flavor);
            self.cfg.saved_vars_path =
                detect_default_saved_vars(&self.cfg.output_path, self.cfg.market.flavor);
        }
        if self.cfg.market != prev_market
            || self.cfg.output_path != prev_output
            || self.cfg.saved_vars_path != prev_sv
        {
            self.config_dirty = true;
            // Persist discrete toggle/dropdown/browse changes immediately; debounce text typing to on_exit/sync.
            if self.cfg.market.flavor != prev_flavor
                || self.cfg.market.region != prev_market.region
                || self.cfg.market.ruleset != prev_market.ruleset
                || self.cfg.market.faction != prev_market.faction
            {
                save_config(&self.cfg);
                self.config_dirty = false;
            }
        }
    }
}

/// Without this, eframe shows its own logo. On macOS an empty icon keeps the one from the app bundle.
fn window_icon() -> Result<egui::IconData> {
    if cfg!(target_os = "macos") {
        return Ok(egui::IconData::default());
    }
    Ok(eframe::icon_data::from_png_bytes(include_bytes!("../assets/icon.png"))?)
}

pub fn run_gui() -> Result<()> {
    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_inner_size([700.0, 640.0])
            .with_min_inner_size([540.0, 460.0])
            .with_title("SellThat Companion")
            // Linux desktops find the icon through sellthat-companion.desktop, which has the same name.
            .with_app_id("sellthat-companion")
            .with_icon(window_icon()?),
        ..Default::default()
    };
    eframe::run_native(
        "SellThat Companion",
        options,
        Box::new(move |_| {
            Ok(Box::new(CompanionApp::new()))
        }),
    )
    .map_err(|e| anyhow::anyhow!("GUI error: {e}"))
}
