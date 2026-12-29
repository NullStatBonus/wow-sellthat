//! The colors of the window: the LibThatThat default look and its five themes, as in the SellThat addon.
//! The Companion cannot load LibThatThat. A test compares these colors with the copy in the addon.
use eframe::egui::{self, Color32, Stroke};

pub const CLASSIC: &str = "classic";

/// id, title, colors. The texts are the ones in `LibThatThat-1.0.lua`.
pub const THEMES: [(&str, &str, &str); 5] = [
    ("hearthforge", "Hearthforge",
        "surface=1d2021 row=282828 control=3c3836 edge=504945 heading=fabd2f text=ebdbb2 muted=a89984 icon=bdae93 selection=fe8019 command=d79921 state=665c54 focus=fabd2f info=83a598 warning=fabd2f error=fb4934 success=b8bb26 progress=8ec07c"),
    ("frostguard", "Frostguard",
        "surface=2e3440 row=3b4252 control=434c5e edge=4c566a heading=88c0d0 text=eceff4 muted=81a1c1 icon=d8dee9 selection=88c0d0 command=5e81ac state=4c566a focus=ebcb8b info=81a1c1 warning=ebcb8b error=bf616a success=a3be8c progress=8fbcbb"),
    ("wildgrove", "Wildgrove",
        "surface=1e2326 row=272e33 control=2e383c edge=414b50 heading=dbbc7f text=d3c6aa muted=9da9a0 icon=a7c080 selection=a7c080 command=83c092 state=374145 focus=e69875 info=7fbbb3 warning=dbbc7f error=e67e80 success=a7c080 progress=83c092"),
    ("arcane-spire", "Arcane Spire",
        "surface=181825 row=1e1e2e control=313244 edge=45475a heading=b4befe text=cdd6f4 muted=a6adc8 icon=bac2de selection=cba6f7 command=89b4fa state=585b70 focus=f5c2e7 info=74c7ec warning=f9e2af error=f38ba8 success=a6e3a1 progress=94e2d5"),
    ("tidecaller", "Tidecaller",
        "surface=002b36 row=073642 control=073642 edge=586e75 heading=fdf6e3 text=eee8d5 muted=839496 icon=93a1a1 selection=2aa198 command=268bd2 state=586e75 focus=cb4b16 info=268bd2 warning=b58900 error=dc322f success=859900 progress=2aa198"),
];

/// LTT Classic: the defaults in LibThatThat's `docs/design-contract.json` (1.0.20).
const DEFAULT: &str = "surface=0e0f11 row=101216 control=131418 edge=454a57 heading=fad187 text=fff0cf muted=c2bdb3 selection=c7a14a \
    command=ebc982 focus=a2e2ff warning=ff983e error=ff947a success=82e5ac";

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Theme {
    pub surface: Color32,
    pub row: Color32,
    pub control: Color32,
    pub edge: Color32,
    pub heading: Color32,
    pub text: Color32,
    pub muted: Color32,
    pub selection: Color32,
    pub command: Color32,
    pub focus: Color32,
    pub warning: Color32,
    pub error: Color32,
    pub success: Color32,
}

fn luminance(c: Color32) -> f32 {
    let linear = |v: u8| {
        let v = v as f32 / 255.0;
        if v <= 0.03928 { v / 12.92 } else { ((v + 0.055) / 1.055).powf(2.4) }
    };
    0.2126 * linear(c.r()) + 0.7152 * linear(c.g()) + 0.0722 * linear(c.b())
}

fn contrast(a: Color32, b: Color32) -> f32 {
    let (a, b) = (luminance(a), luminance(b));
    (a.max(b) + 0.05) / (a.min(b) + 0.05)
}

/// Mixes `part` of `b` into `a`.
pub fn mix(a: Color32, b: Color32, part: f32) -> Color32 {
    let m = |a: u8, b: u8| (a as f32 + (b as f32 - a as f32) * part).round() as u8;
    Color32::from_rgb(m(a.r(), b.r()), m(a.g(), b.g()), m(a.b(), b.b()))
}

/// Some palettes have a color that is too dark for small text on a card.
fn readable(mut c: Color32, on: Color32) -> Color32 {
    for _ in 0..20 {
        if contrast(c, on) >= 4.5 {
            break;
        }
        c = mix(c, Color32::WHITE, 0.1);
    }
    c
}

/// The title of the theme that `id` shows. An unknown id shows the default look.
pub fn title(id: &str) -> &'static str {
    THEMES.iter().find(|t| t.0 == id).map_or("LTT Classic", |t| t.1)
}

impl Theme {
    pub fn of(id: &str) -> Self {
        let colors = THEMES.iter().find(|t| t.0 == id).map_or(DEFAULT, |t| t.2);
        let get = |name: &str| {
            let hex = colors.split_whitespace().find_map(|c| c.strip_prefix(name)?.strip_prefix('='));
            let n = hex.and_then(|h| u32::from_str_radix(h, 16).ok()).unwrap_or(0xff_00ff);
            Color32::from_rgb((n >> 16) as u8, (n >> 8) as u8, n as u8)
        };
        let row = get("row");
        let ink = |name| readable(get(name), row);
        Self {
            surface: get("surface"), row, control: get("control"), edge: get("edge"),
            heading: ink("heading"), text: ink("text"), muted: ink("muted"),
            selection: get("selection"), command: get("command"), focus: get("focus"),
            warning: ink("warning"), error: ink("error"), success: ink("success"),
        }
    }

    /// The label color for a button with the command color.
    pub fn command_ink(&self) -> Color32 {
        let dark = Color32::from_rgb(41, 26, 6);
        if contrast(dark, self.command) >= contrast(Color32::WHITE, self.command) { dark } else { Color32::WHITE }
    }

    pub fn show(&self, ctx: &egui::Context) {
        let mut v = egui::Visuals::dark();
        v.panel_fill = self.surface;
        v.window_fill = self.surface;
        v.window_stroke = Stroke::new(1.0_f32, self.edge);
        v.extreme_bg_color = mix(self.surface, Color32::BLACK, 0.35);
        v.faint_bg_color = self.row;
        v.hyperlink_color = self.heading;
        v.warn_fg_color = self.warning;
        v.error_fg_color = self.error;
        v.selection.bg_fill = mix(self.surface, self.selection, 0.35);
        v.selection.stroke = Stroke::new(1.0_f32, self.text);
        let w = &mut v.widgets;
        w.noninteractive.bg_fill = self.row;
        w.noninteractive.weak_bg_fill = self.row;
        w.noninteractive.bg_stroke = Stroke::new(1.0_f32, self.edge);
        w.noninteractive.fg_stroke = Stroke::new(1.0_f32, self.text);
        for (state, lift) in [(&mut w.inactive, 0.0), (&mut w.hovered, 0.08), (&mut w.active, 0.16), (&mut w.open, 0.08)] {
            state.bg_fill = mix(self.control, Color32::WHITE, 0.06 + lift);
            state.weak_bg_fill = state.bg_fill;
            state.fg_stroke = Stroke::new(1.0_f32, self.text);
        }
        w.hovered.bg_stroke = Stroke::new(1.0_f32, self.selection);
        w.active.bg_stroke = Stroke::new(1.0_f32, self.focus);
        ctx.set_visuals(v);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIBRARY: &str = include_str!("../../../SellThat/Libs/LibThatThat-1.0/LibThatThat-1.0.lua");

    #[test]
    fn the_themes_match_the_library_in_the_addon() {
        for (id, title, colors) in THEMES {
            assert!(LIBRARY.contains(&format!("{{id=\"{id}\",title=\"{title}\"")), "{id}");
            assert!(LIBRARY.contains(&format!("colors=\"{colors}\"")), "{id} colors");
        }
        assert_eq!(LIBRARY.matches("colors=\"surface=").count(), THEMES.len());
    }

    #[test]
    fn the_default_window_color_matches_the_library() {
        assert!(LIBRARY.contains("rgb = rgb or {.055, .059, .067}"));
        assert_eq!(Theme::of(CLASSIC).surface, Color32::from_rgb(14, 15, 17));
        assert_eq!(Theme::of("gone"), Theme::of(CLASSIC));
        assert_eq!(title("gone"), "LTT Classic");
    }

    #[test]
    fn text_is_readable_in_every_theme() {
        for id in THEMES.iter().map(|t| t.0).chain([CLASSIC]) {
            let t = Theme::of(id);
            for c in [t.heading, t.text, t.muted, t.warning, t.error, t.success] {
                assert!(contrast(c, t.row) >= 4.5, "{id} {c:?}");
            }
            assert!(contrast(t.command_ink(), t.command) >= 4.0, "{id} button");
        }
    }
}
