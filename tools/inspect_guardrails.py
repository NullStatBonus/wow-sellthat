#!/usr/bin/env python3
"""Extract structured repository facts as JSON for Open Policy Agent (OPA) / Conftest Rego guardrails.

Usage:
    python3 tools/inspect_guardrails.py [-o build/guardrails_input.json]

Each `g*` section emits repository and runtime facts from the codebase so `policy/*.rego` owns the policy
decisions, thresholds, cross-table checks, and violation messages.
"""
from __future__ import annotations

import argparse
import library_pins
import ast
import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ADDON = ROOT / "SellThat"
COMPANION = ROOT / "companion"


def rel(p: Path) -> str:
    return p.relative_to(ROOT).as_posix()


def strip_lua_comments(line: str) -> str:
    """Strip single-line `--` comments while preserving string literals."""
    out: list[str] = []
    i = 0
    n = len(line)
    in_str: str | None = None
    while i < n:
        ch = line[i]
        if in_str is not None:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(line[i + 1])
                i += 2
                continue
            if ch == in_str:
                in_str = None
            i += 1
            continue
        if ch in ('"', "'"):
            in_str = ch
            out.append(ch)
            i += 1
            continue
        if ch == "-" and i + 1 < n and line[i + 1] == "-":
            break
        out.append(ch)
        i += 1
    return "".join(out)


def strip_lua_strings(code: str) -> str:
    """Replace double- and single-quoted Lua string literals with `\"\"`."""
    return re.sub(r'"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'', '""', code)


def addon_lua_files(*, exclude_libs: bool = True) -> list[Path]:
    out: list[Path] = []
    for p in sorted(ADDON.rglob("*.lua")):
        if exclude_libs and "Libs" in p.parts:
            continue
        out.append(p)
    return out


def extract_top_level_lua_functions(text: str) -> list[tuple[str, int, list[tuple[int, str]]]]:
    """Extract top-level `function Name(...) ... end` blocks (column-0 `function` .. column-0 `end`)."""
    blocks: list[tuple[str, int, list[tuple[int, str]]]] = []
    cur_name: str | None = None
    cur_start = 0
    cur_lines: list[tuple[int, str]] = []
    for lineno, raw in enumerate(text.splitlines(), 1):
        m = re.match(r"^(?:local\s+)?function\s+([A-Za-z0-9_.:]+)\s*\(", raw)
        if m and cur_name is None:
            cur_name = m.group(1)
            cur_start = lineno
            cur_lines = [(lineno, raw)]
            if re.search(r"\bend\s*(?:--.*)?$", strip_lua_comments(raw)):
                blocks.append((cur_name, cur_start, cur_lines))
                cur_name = None
            continue
        if cur_name is not None:
            cur_lines.append((lineno, raw))
            if re.match(r"^end\b", raw):
                blocks.append((cur_name, cur_start, cur_lines))
                cur_name = None
    return blocks


# ---- G1.11: Pooled dynamic UI & bounded redraws -----------------------------------------------------


def inspect_g1_11() -> dict:
    ui_dir = ADDON / "UI"
    ui_files = []
    create_rx = re.compile(r"\b(CreateFrame|CreateTexture|CreateFontString|CreateLine)\s*\(")
    for p in sorted(ui_dir.glob("*.lua")):
        text = p.read_text(encoding="utf-8")
        set_parent_nil = []
        for lineno, raw in enumerate(text.splitlines(), 1):
            code = strip_lua_strings(strip_lua_comments(raw))
            if re.search(r":SetParent\s*\(\s*nil\s*\)", code):
                set_parent_nil.append({"line": lineno, "code": raw.strip()})

        unpooled_creates = []
        for fn_name, _, fn_lines in extract_top_level_lua_functions(text):
            short = fn_name.split(".")[-1].split(":")[-1]
            if not re.search(r"(?:Redraw|Refresh)$", short):
                continue
            for lineno, raw in fn_lines:
                code = strip_lua_strings(strip_lua_comments(raw))
                m = create_rx.search(code)
                if m:
                    unpooled_creates.append({
                        "fn": fn_name,
                        "line": lineno,
                        "call": m.group(1),
                        "code": raw.strip(),
                    })
        ui_files.append({
            "path": rel(p),
            "set_parent_nil_lines": set_parent_nil,
            "unpooled_redraw_creates": unpooled_creates,
        })

    widgets_text = (ui_dir / "Widgets.lua").read_text(encoding="utf-8")
    chart_resize = {"path": "SellThat/UI/Widgets.lua", "found": False, "has_dimension_early_return": False}
    for fn_name, _, fn_lines in extract_top_level_lua_functions(widgets_text):
        if fn_name == "Chart:Resize":
            body = "\n".join(strip_lua_comments(r) for _, r in fn_lines)
            chart_resize["found"] = True
            chart_resize["has_dimension_early_return"] = bool(
                re.search(r"if\s+self\.w\s*==\s*w\s+and\s+self\.h\s*==\s*h\s+then\s+return\b", body)
            )
            break

    report_text = (ui_dir / "Report.lua").read_text(encoding="utf-8")
    overview = {"path": "SellThat/UI/Report.lua", "found": False, "calls_findata": False, "calls_realized7d": False}
    for fn_name, _, fn_lines in extract_top_level_lua_functions(report_text):
        if fn_name.endswith(":DrawOverview") or fn_name.endswith(".DrawOverview"):
            body = "\n".join(strip_lua_comments(r) for _, r in fn_lines)
            overview["found"] = True
            overview["calls_findata"] = bool(re.search(r"\bFinData\s*\(", body))
            overview["calls_realized7d"] = bool(re.search(r"\bRealized7d\s*\(", body))
            break

    return {
        "ui_files": ui_files,
        "chart_resize": chart_resize,
        "report_overview": overview,
    }


# ---- G1.12: Off-screen search & pre-qualification item APIs -----------------------------------------


def inspect_g1_12() -> dict:
    game_rx = re.compile(
        r"\b(Adapter\.[A-Za-z0-9_]+|C_Item\.[A-Za-z0-9_]+|C_Container\.[A-Za-z0-9_]+|"
        r"C_AuctionHouse\.[A-Za-z0-9_]+|GetItemInfo\b|RequestLoadItemDataByID\b|CreateFrame\b)"
    )
    model_data_calls = []
    for sub in ("Model", "Data"):
        for p in sorted((ADDON / sub).glob("*.lua")):
            for lineno, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                code = strip_lua_strings(strip_lua_comments(raw))
                m = game_rx.search(code)
                if m:
                    model_data_calls.append({
                        "path": rel(p),
                        "line": lineno,
                        "symbol": m.group(1),
                        "code": raw.strip(),
                    })

    core_text = (ADDON / "Core" / "Core.lua").read_text(encoding="utf-8")
    flip_prequal = {
        "path": "SellThat/Core/Core.lua",
        "found": False,
        "uses_static_vendor_data": False,
        "pre_qual_loading_calls": [],
    }
    load_rx = re.compile(r"\b(VendorSellPrice|ItemName|ItemInfo|ItemDetails|GetItemInfo|RequestLoadItemDataByID)\s*\(")
    for fn_name, _, fn_lines in extract_top_level_lua_functions(core_text):
        if fn_name == "Core.FlipRows":
            flip_prequal["found"] = True
            for lineno, raw in fn_lines:
                code = strip_lua_strings(strip_lua_comments(raw))
                if "E.Opportunities(" in code:
                    break
                if "VendorData.SellPrice" in code:
                    flip_prequal["uses_static_vendor_data"] = True
                m = load_rx.search(code)
                if m:
                    flip_prequal["pre_qual_loading_calls"].append({
                        "line": lineno,
                        "call": m.group(1),
                        "code": raw.strip(),
                    })
            break

    report_text = (ADDON / "UI" / "Report.lua").read_text(encoding="utf-8")
    m_deb = re.search(
        r'kind\s*=\s*"search"[^}]*?\bset\s*=\s*function\s*\([^}]*?A\.After\(\s*([0-9]*\.?[0-9]+)\s*,',
        report_text,
        re.DOTALL,
    )
    debounce_sec = float(m_deb.group(1)) if m_deb else None

    filter_loading_calls = []
    uses_cached_name = False
    for fn_name, _, fn_lines in extract_top_level_lua_functions(report_text):
        body_raw = "\n".join(r for _, r in fn_lines)
        if "self.search" in body_raw and "CachedItemName" in body_raw:
            uses_cached_name = True
            for lineno, raw in fn_lines:
                code = strip_lua_strings(strip_lua_comments(raw))
                m = re.search(r"\b(?:C|Core|ns\.Core)\.ItemName\s*\(|\bA\.Item(?:Info|Details)\s*\(", code)
                if m:
                    guarded = bool(re.search(r"\bwatch\b", code) and re.search(r"\bpicked\b", code))
                    filter_loading_calls.append({
                        "line": lineno,
                        "call": m.group(0).strip(),
                        "guarded_by_watch_or_picked": guarded,
                        "code": raw.strip(),
                    })

    return {
        "model_data_game_calls": model_data_calls,
        "flip_prequal": flip_prequal,
        "search_filter": {
            "path": "SellThat/UI/Report.lua",
            "uses_debounce": m_deb is not None,
            "debounce_seconds": debounce_sec,
            "uses_cached_item_name": uses_cached_name,
            "filter_loading_calls": filter_loading_calls,
        },
    }


# ---- G2.10: Money & basis-point arithmetic only in Rules.lua ----------------------------------------


MONEY_PATTERNS: list[tuple[str, re.Pattern[str]]] = [
    ("fee_or_zone_float_mul", re.compile(r"\*\s*0?\.(?:0?5|15|70?|85|95)\b")),
    ("bp_divisor_10000", re.compile(r"/\s*10000\b")),
    ("cut_bp_literal", re.compile(r"\*\s*(?:1500|500)\s*/")),
    ("zone_ratio_float", re.compile(r"\bzoneRatio\s*=\s*0\.")),
    (
        "direct_money_or_bp_div_mul",
        re.compile(
            r"\b(?:buyout|basisTotal|basisUnit|cutBp|marginBp|minMarginBp|netUnit|resetCost)\s*[\*/]\s*[A-Za-z0-9_(]"
        ),
    ),
]

STRATEGY_FILES = [
    "SellThat/Model/Reset.lua",
    "SellThat/Model/Cancel.lua",
    "SellThat/Model/Sniper.lua",
    "SellThat/Model/VendorArb.lua",
    "SellThat/Model/Flips.lua",
    "SellThat/Model/Engine.lua",
]


def sha256_file(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def inspect_g2_10() -> dict:
    addon_rules = ADDON / "Model" / "Rules.lua"
    shared_rules = ROOT / "shared" / "Model" / "Rules.lua"

    outside_hits = []
    for p in addon_lua_files():
        if p == addon_rules:
            continue
        for lineno, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_lua_strings(strip_lua_comments(raw))
            for kind, rx in MONEY_PATTERNS:
                if rx.search(code):
                    ctx = "money_or_unknown"
                    if "SetColorTexture(" in code and re.search(r"\balpha\s*\*", code):
                        ctx = "ui_alpha"
                    elif p.name == "Window.lua" and re.search(r"\b(?:sw|sh)\s*\*\s*0\.70\b", code):
                        ctx = "ui_screen_size"
                    outside_hits.append({
                        "path": rel(p),
                        "line": lineno,
                        "kind": kind,
                        "context": ctx,
                        "code": raw.strip(),
                    })

    strategies = []
    for srel in STRATEGY_FILES:
        sp = ROOT / srel
        text = sp.read_text(encoding="utf-8")
        clean = "\n".join(strip_lua_strings(strip_lua_comments(l)) for l in text.splitlines())
        delegates = bool(re.search(r"\b(?:R|Rules|ns\.Rules)\.[A-Za-z0-9_]+", clean))
        strategies.append({
            "path": srel,
            "exists": sp.exists(),
            "delegates_to_rules": delegates,
        })

    rules_text = addon_rules.read_text(encoding="utf-8")
    exports = sorted(
        set(re.findall(r"^function\s+(?:Rules|R)\.([A-Za-z0-9_]+)\s*\(", rules_text, re.MULTILINE))
        | set(re.findall(r"^(?:Rules|R)\.([A-Za-z0-9_]+)\s*=", rules_text, re.MULTILINE))
    )

    mutate_text = (ROOT / "tools" / "mutate_rules.py").read_text(encoding="utf-8")
    mutant_count = len(re.findall(r'^\s*\(\s*"[^"]+"\s*,', mutate_text, re.MULTILINE))

    return {
        "addon_rules_sha256": sha256_file(addon_rules),
        "shared_rules_sha256": sha256_file(shared_rules),
        "outside_money_math": outside_hits,
        "strategy_modules": strategies,
        "rules_exports": exports,
        "mutant_count": mutant_count,
    }


# ---- G4.7: C_AuctionHouse vs legacy AH unit-vs-stack parity -----------------------------------------


def inspect_g4_7() -> dict:
    ah_path = ADDON / "Core" / "Adapter_AH.lua"
    ah_text = ah_path.read_text(encoding="utf-8")

    m_pi = re.search(
        r'HookMethod\(\s*house\s*,\s*"PostItem"\s*,\s*function\([^)]*\)(.*?)end\)',
        ah_text,
        re.DOTALL,
    )
    pi_body = m_pi.group(1) if m_pi else ""
    m_pi_qty = re.search(r"\bqty\s*=\s*(\d+)", pi_body)
    m_pi_dep = re.search(r'CalculateItemDeposit"\s*,\s*location\s*,\s*duration\s*,\s*(\d+)\s*\)', pi_body)

    m_pc = re.search(
        r'HookMethod\(\s*house\s*,\s*"PostCommodity"\s*,\s*function\([^)]*\)(.*?)end\)',
        ah_text,
        re.DOTALL,
    )
    pc_body = m_pc.group(1) if m_pc else ""
    m_pc_stacks = re.search(r"\bstacks\s*=\s*(\d+)", pc_body)

    core_text = (ADDON / "Core" / "Core.lua").read_text(encoding="utf-8")
    on_posted_body = ""
    for fn_name, _, fn_lines in extract_top_level_lua_functions(core_text):
        if fn_name == "Core.OnPosted":
            on_posted_body = "\n".join(strip_lua_comments(r) for _, r in fn_lines)
            break

    owned_body = ""
    for fn_name, _, fn_lines in extract_top_level_lua_functions(ah_text):
        if fn_name == "A.OwnedAuctions":
            owned_body = "\n".join(strip_lua_comments(r) for _, r in fn_lines)
            break

    client_branches = []
    branch_rx = re.compile(r"\b(WOW_PROJECT_ID|LE_EXPANSION_[A-Z0-9_]*|GetBuildInfo)\b")
    for p in addon_lua_files():
        for lineno, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_lua_strings(strip_lua_comments(raw))
            m = branch_rx.search(code)
            if m:
                client_branches.append({"path": rel(p), "line": lineno, "symbol": m.group(1), "code": raw.strip()})

    cancel_test = (ROOT / "tests" / "test_cancel.lua").read_text(encoding="utf-8")
    ct_hooks = (ROOT / "tests" / "ct" / "test_hooks.lua").read_text(encoding="utf-8")

    return {
        "post_item_hook": {
            "found": m_pi is not None,
            "qty_per_auction": int(m_pi_qty.group(1)) if m_pi_qty else None,
            "stacks_uses_quantity": bool(re.search(r"\bstacks\s*=\s*quantity\b", pi_body)),
            "deposit_qty_arg": int(m_pi_dep.group(1)) if m_pi_dep else None,
        },
        "post_commodity_hook": {
            "found": m_pc is not None,
            "qty_uses_quantity": bool(re.search(r"\bqty\s*=\s*quantity\b", pc_body)),
            "stacks": int(m_pc_stacks.group(1)) if m_pc_stacks else None,
            "passes_unit_price": bool(re.search(r"\bunitPrice\s*=\s*unitPrice\b", pc_body)),
        },
        "on_posted_multiplies_unit_via_rules": bool(
            re.search(r"\b(?:F|R|ns\.Rules)\.Mul\(\s*info\.unitPrice\s*,\s*qty\s*\)", on_posted_body)
        ),
        "owned_auctions_normalizes_commodity": bool(
            re.search(r"qty\s*==\s*1\s+and\s+buyout\s+or\s+\(?ns\.Rules\s+and\s+ns\.Rules\.Mul\(\s*buyout\s*,\s*qty\s*\)", owned_body)
        ),
        "client_name_branches": client_branches,
        "tests": {
            "unit_cancel_covers_commodity_qty": bool(re.search(r"unitPrice\b|qty\s*=\s*[2-9]\d*", cancel_test)),
            "ct_hooks_covers_era": 'clients = { "era" }' in ct_hooks,
            "ct_hooks_covers_forever": 'clients = { "forever" }' in ct_hooks,
        },
    }


# ---- G5.10: Localization format validity, key parity & whole-sentence UI ----------------------------


EXPECTED_LOCALES = ["enUS", "deDE", "frFR", "esES", "ruRU", "zhCN"]
REAL_FMT_RX = re.compile(r"%[0-9.\-]*[dsfxDSFX]")
ANY_PCT_TOKEN_RX = re.compile(r"%(?:%|[0-9.\-]*[A-Za-z]|.)")


def unescape_lua_string(raw: str) -> str:
    out: list[str] = []
    i = 0
    n = len(raw)
    while i < n:
        if raw[i] == "\\" and i + 1 < n:
            nxt = raw[i + 1]
            if nxt == "n":
                out.append("\n")
            elif nxt == "r":
                out.append("\r")
            elif nxt == "t":
                out.append("\t")
            elif nxt in ('"', "'", "\\"):
                out.append(nxt)
            else:
                out.append(nxt)
            i += 2
        else:
            out.append(raw[i])
            i += 1
    return "".join(out)


def parse_locale_entries(path: Path) -> dict[str, str]:
    entries: dict[str, str] = {}
    rx = re.compile(r'L\["((?:\\.|[^"\\])*)"\]\s*=\s*(true|"((?:\\.|[^"\\])*)")')
    for raw in path.read_text(encoding="utf-8").splitlines():
        code = strip_lua_comments(raw)
        for m in rx.finditer(code):
            k = unescape_lua_string(m.group(1))
            v = k if m.group(2) == "true" else unescape_lua_string(m.group(3) or "")
            entries[k] = v
    return entries


def format_specifiers_and_error(key: str, val: str) -> tuple[list[str], str | None]:
    formatted = bool(REAL_FMT_RX.search(key))
    if not formatted:
        return REAL_FMT_RX.findall(val), None
    specs: list[str] = []
    for m in ANY_PCT_TOKEN_RX.finditer(val):
        tok = m.group(0)
        if tok == "%%":
            continue
        if not re.fullmatch(r"%[0-9.\-]*[dsfxDSFX]", tok):
            return specs, f"invalid format token {tok!r}"
        specs.append(tok)
    return specs, None


def inspect_g5_10() -> dict:
    loc_dir = ADDON / "Locales"
    en_entries = parse_locale_entries(loc_dir / "enUS.lua")
    en_keys = set(en_entries)
    en_specs = {k: format_specifiers_and_error(k, v)[0] for k, v in en_entries.items()}

    packs = []
    for loc in EXPECTED_LOCALES:
        p = loc_dir / f"{loc}.lua"
        if not p.exists():
            packs.append({"locale": loc, "exists": False})
            continue
        text = p.read_text(encoding="utf-8")
        entries = en_entries if loc == "enUS" else parse_locale_entries(p)
        has_guard = True if loc == "enUS" else bool(re.search(rf'GetLocale\(\)\s*~=\s*"{loc}"', text))
        keys = set(entries)
        missing = sorted(en_keys - keys)
        extra = sorted(keys - en_keys)
        raw_pipes = sorted(k for k, v in entries.items() if "|" in v)
        invalid_fmt = []
        mismatched = []
        for k, v in sorted(entries.items()):
            specs, err = format_specifiers_and_error(k, v)
            if err is not None:
                invalid_fmt.append({"key": k, "error": err})
            elif k in en_specs and specs != en_specs[k]:
                mismatched.append(k)
        packs.append({
            "locale": loc,
            "exists": True,
            "has_locale_guard": has_guard,
            "key_count": len(entries),
            "missing_keys": missing,
            "extra_keys": extra,
            "raw_pipe_keys": raw_pipes,
            "invalid_format_keys": invalid_fmt,
            "mismatched_specifier_keys": mismatched,
        })

    ui_concats = []
    for p in sorted((ADDON / "UI").glob("*.lua")):
        for lineno, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_lua_comments(raw)
            masked = re.sub(r'\bL\["(?:\\.|[^"\\])*"\]', "__LOCALE_SENTENCE__", code)
            masked = strip_lua_strings(masked)
            if re.search(r"__LOCALE_SENTENCE__\s*\.\.|\.\.\s*__LOCALE_SENTENCE__", masked):
                ui_concats.append({"path": rel(p), "line": lineno, "code": raw.strip()})

    var_keys = []
    for p in addon_lua_files():
        if "Locales" in p.parts or p.name == "Rules.lua":
            continue
        for lineno, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            code = strip_lua_comments(raw)
            if re.search(r'(?<![A-Za-z0-9_])L\[(?!\s*")', code):
                var_keys.append({"path": rel(p), "line": lineno, "code": raw.strip()})

    return {
        "expected_locales": EXPECTED_LOCALES,
        "packs": packs,
        "ui_concatenations": ui_concats,
        "variable_keys": var_keys,
    }


# ---- G6.8: TOC, CHANGELOG, Layout sheet, and foundation plan sync -----------------------------------


def parse_semver_int(ver: str) -> int | None:
    m = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)(?:-(?:alpha|beta|rc)(?:\.?\d+)?)?", ver.strip())
    if not m:
        return None
    return int(m.group(1)) * 10000 + int(m.group(2)) * 100 + int(m.group(3))


def inspect_g6_8() -> dict:
    tocs = []
    for name in ("SellThat_Vanilla.toc", "SellThat_Camelot.toc"):
        tp = ADDON / name
        ver = ""
        files = []
        for raw in tp.read_text(encoding="utf-8").splitlines():
            s = raw.strip()
            if s.startswith("## Version:"):
                ver = s.split(":", 1)[1].strip()
            elif s and not s.startswith("#"):
                files.append(s.replace("\\", "/"))
        tocs.append({
            "path": rel(tp),
            "version": ver,
            "version_int": parse_semver_int(ver),
            "files": files,
        })

    changelog_versions = re.findall(
        r"^##\s+(\d+\.\d+\.\d+(?:-(?:alpha|beta|rc)(?:\.?\d+)?)?)\s*$",
        (ROOT / "CHANGELOG.md").read_text(encoding="utf-8"),
        re.MULTILINE,
    )

    layout_text = (ADDON / "Model" / "Layout.lua").read_text(encoding="utf-8")
    opp_body = ""
    for fn_name, _, fn_lines in extract_top_level_lua_functions(layout_text):
        if fn_name == "Lay.Opp":
            opp_body = "\n".join(strip_lua_comments(r) for _, r in fn_lines)
            break
    returned_keys: set[str] = set()
    for m in re.finditer(r"return\s*\{(.*?)\n\s*\}", opp_body, re.DOTALL):
        block = re.sub(r"\{[^{}]*\}", "{}", m.group(1))
        for km in re.finditer(r"\b([A-Za-z_][A-Za-z0-9_]*)\s*=", block):
            key = km.group(1)
            if key not in {"C", "D", "listH", "compact", "autopilot"}:
                returned_keys.add(key)

    ux_doc = (ROOT / "docs" / "ux-layout.md").read_text(encoding="utf-8").lower()
    region_aliases = {
        "nav": ["page navigation", "`nav`"],
        "overview": ["`overview`", "gold overview"],
        "banner": ["`banner`", "stale-scan"],
        "stepper": ["`stepper`", "action stepper"],
        "filter": ["`filter`", "filter bar"],
        "status": ["`status`", "scan and house"],
        "trade": ["open the auction house to trade", "`trade`"],
        "header": ["column header", "`header`"],
        "list": ["list and scrollbar", "`list`"],
        "bar": ["scrollbar", "`bar`"],
        "detail": ["selection detail", "`detail`"],
        "pane": ["uipanelscrollframetemplate at pane", "`pane`"],
        "paneBar": ["`panebar`", "16-wide bar at (panew"],
    }
    documented_regions = sorted(
        k for k in returned_keys if any(alias in ux_doc for alias in region_aliases.get(k, [k.lower()]))
    )

    plan_path = ROOT / "plans" / "sellthat.foundation.yaml"
    plan_text = plan_path.read_text(encoding="utf-8") if plan_path.exists() else ""
    m_off_ver = re.search(r"hook:\s*versionAtLeast\s*\n\s*args:\s*\[(\d+)\]", plan_text)
    m_s1_ver = re.search(r"key:\s*entry\.version\s*\n\s*op:\s*ge\s*\n\s*value:\s*(\d+)", plan_text)
    tocs_listed = sorted(set(re.findall(r"SellThat/SellThat_[A-Za-z]+\.toc", plan_text)))

    startup_path = ROOT / "tests" / "ct" / "test_startup.lua"
    startup_text = startup_path.read_text(encoding="utf-8") if startup_path.exists() else ""
    m_startup_ver = re.search(r'ctx\.entry\(\s*"version"\s*\)\s*,\s*(\d+)', startup_text)

    return {
        "tocs": tocs,
        "changelog_versions": changelog_versions,
        "layout_opp_regions": sorted(returned_keys),
        "ux_layout_documented_regions": documented_regions,
        "foundation_plan": {
            "exists": plan_path.exists(),
            "offline_version_min": int(m_off_ver.group(1)) if m_off_ver else None,
            "s1_version_min": int(m_s1_ver.group(1)) if m_s1_ver else None,
            "tocs_listed": tocs_listed,
        },
        "ct_startup_version": int(m_startup_ver.group(1)) if m_startup_ver else None,
    }


# ---- G7.1: Companion untrusted HTTP & SavedVariables bounds -----------------------------------------


def parse_rust_int_expr(expr: str) -> int | None:
    cleaned = expr.strip().replace("_", "")
    cleaned = re.sub(r"(\d+)u(?:32|64|size)\b", r"\1", cleaned)
    if re.fullmatch(r"[0-9+\-*/()<>\s]+", cleaned):
        try:
            val = eval(cleaned, {"__builtins__": {}}, {})  # Safe: digits and arithmetic operators only
            return int(val) if isinstance(val, int) else None
        except Exception:
            return None
    return None


def find_rust_const(text: str, name: str) -> int | None:
    m = re.search(rf"\bconst\s+{re.escape(name)}\s*:[^=]+=\s*([^;]+);", text)
    return parse_rust_int_expr(m.group(1)) if m else None


def inspect_g7_1() -> dict:
    web_rs = (COMPANION / "src" / "web.rs").read_text(encoding="utf-8")
    plugin_rs = (COMPANION / "src" / "plugin.rs").read_text(encoding="utf-8")
    spec = COMPANION / "plugins" / "spec" / "v1"
    limits = json.loads((spec / "api.json").read_text(encoding="utf-8"))["limits"]
    manifest = json.loads((spec / "manifest.schema.json").read_text(encoding="utf-8"))["properties"]
    lua_export = (COMPANION / "src" / "lua_export.rs").read_text(encoding="utf-8")
    model_rs = (COMPANION / "src" / "model.rs").read_text(encoding="utf-8")
    fin_export = (COMPANION / "src" / "finance_export.rs").read_text(encoding="utf-8")

    # Every Companion file that can open a connection. Test files do not ship.
    source_clients = []
    for sp in sorted((COMPANION / "src").rglob("*.rs")):
        st = sp.read_text(encoding="utf-8")
        if sp.name.endswith("_tests.rs") or not re.search(r"\breqwest::blocking|\bTcpStream\b|\bureq\b", st):
            continue
        source_clients.append({
            "path": rel(sp),
            "uses_bounded_reader": ".take(max + 1).read_to_end(" in st,
            "uses_unbounded_reqwest_json": bool(re.search(r"\.(json|bytes|text)(::<[^>]*>)?\(\)", st)),
        })

    max_copper = find_rust_const(model_rs, "MAX_LUA_COPPER")

    return {
        "max_http_body_bytes": limits.get("reply_mb", 0) * 1024 * 1024,
        "plugin_limits": {**limits, "min_interval_minutes": manifest["min_interval_minutes"].get("minimum")},
        "process_starters": sorted(rel(p) for p in (COMPANION / "src").rglob("*.rs") if re.search(r"\bCommand::new\b", p.read_text(encoding="utf-8"))),
        "sandboxes_plugins": all(s in plugin_rs for s in ("lua.sandbox(true)?", "lua.set_memory_limit(", "lua.set_interrupt(", "ChunkMode::Text")),
        "sends_one_paced_request_at_a_time": all(s in web_rs for s in (
            ".pool_max_idle_per_host(1)", "Policy::none()", "self.limits.request_spacing_ms).saturating_sub(last.elapsed())", "self.refused = Some(")),
        "source_clients": source_clients,
        "max_calendar_span_days": find_rust_const(lua_export, "MAX_CALENDAR_SPAN_DAYS"),
        "max_lua_copper_str": str(max_copper) if max_copper is not None else None,
        "max_parse_depth": find_rust_const(fin_export, "MAX_PARSE_DEPTH"),
        "validates_https_attribution_url": bool(
            re.search(r'fn\s+sanitize_url\b.*?starts_with\(\s*"https://"\s*\)', lua_export, re.DOTALL)
        ),
        "escapes_lua_control_bytes": bool(
            re.search(r"c\s*<\s*0x20\s*\|\|\s*c\s*==\s*0x7f", lua_export) and r"\\{:03}" in lua_export
        ),
        "escapes_wow_pipes": bool(re.search(r'b\'\|\'\s+if\s+escape_wow_pipes\s*=>\s*out\.push_str\(\s*"\|\|"\s*\)', lua_export)),
        "sanitizes_csv_formulas": bool(
            re.search(r"fn\s+sanitize_formula_text\b", fin_export)
            and all(tok in fin_export for tok in ("'='", "'+'", "'-'", "'@'"))
        ),
    }


# ---- G7.2: Companion atomic, monotonic delivery -----------------------------------------------------


def inspect_g7_2() -> dict:
    stub_path = ADDON / "Data" / "OutsidePrices.lua"
    stub_text = stub_path.read_text(encoding="utf-8") if stub_path.exists() else ""
    stub_non_comment = [
        strip_lua_comments(l).strip()
        for l in stub_text.splitlines()
        if strip_lua_comments(l).strip()
    ]
    outside_stub = {
        "path": "SellThat/Data/OutsidePrices.lua",
        "exists": stub_path.exists(),
        "non_comment_lines": len(stub_non_comment),
        "contains_generated_dataset": (
            "generatedAt" in stub_text or "SellThat_OutsideData" in stub_text or "items" in stub_text
        ),
    }
    forbidden = []
    if (ADDON / "OutsidePrices.lua").exists():
        forbidden.append("SellThat/OutsidePrices.lua")

    lua_export = (COMPANION / "src" / "lua_export.rs").read_text(encoding="utf-8")
    paths_rs = (COMPANION / "src" / "paths.rs").read_text(encoding="utf-8")

    m_atomic = re.search(r"pub\s+fn\s+write_bytes_atomic\b(.*?)\n\}", paths_rs, re.DOTALL)
    atomic_body = m_atomic.group(1) if m_atomic else ""

    raw_fs_writes = []
    for rp in sorted((COMPANION / "src").rglob("*.rs")):
        rtext = rp.read_text(encoding="utf-8")
        prod_part = rtext.split("#[cfg(test)]", 1)[0]
        for lineno, raw in enumerate(prod_part.splitlines(), 1):
            stripped = raw.split("//", 1)[0]
            if re.search(r"\bfs::write\s*\(", stripped):
                raw_fs_writes.append({"path": rel(rp), "line": lineno, "code": raw.strip()})

    return {
        "outside_stub": outside_stub,
        "forbidden_addon_files": forbidden,
        "emits_generated_at_monotonic_guard": (
            "(_G.SellThat_OutsideData.generatedAt or 0) <= (data.generatedAt or 0)" in lua_export
        ),
        "emits_shared_primary_items_local": (
            '"local primary_items = "' in lua_export and 'Some("primary_items")' in lua_export
        ),
        "atomic_writer": {
            "defined": m_atomic is not None,
            "uses_pid": "std::process::id()" in atomic_body,
            "uses_atomic_seq": "TMP_COUNTER.fetch_add" in atomic_body,
            "calls_sync_all": ".sync_all()" in atomic_body,
            "calls_rename": "fs::rename(" in atomic_body,
        },
        "raw_fs_writes": raw_fs_writes,
    }


# ---- G7.3: Static data generator invariants ---------------------------------------------------------


def render_expected_vendor_lua(data: dict) -> str:
    import importlib.util

    spec = importlib.util.spec_from_file_location("gen_vendor_data", ROOT / "tools" / "gen_vendor_data.py")
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    if hasattr(mod, "render_vendor_lua"):
        return mod.render_vendor_lua(data)
    return ""


def inspect_g7_3() -> dict:
    vendor_json = json.loads((ROOT / "tools" / "vendor_inputs.json").read_text(encoding="utf-8"))
    sell_prices = []
    for k, v in vendor_json.get("sellPrices", {}).items():
        sell_prices.append({"item_id": int(k), "sell": v})
    sell_prices.sort(key=lambda r: r["item_id"])

    limited = []
    for row in vendor_json.get("limitedStock", []):
        limited.append({
            "item_id": row.get("itemID"),
            "npc_buy": row.get("npcBuy"),
            "faction": row.get("faction"),
            "name": row.get("name"),
        })

    vendor_lua_path = ADDON / "Data" / "VendorData.lua"
    expected_lua = render_expected_vendor_lua(vendor_json)
    actual_lua = vendor_lua_path.read_text(encoding="utf-8") if vendor_lua_path.exists() else ""

    tp = ROOT / "THIRD_PARTY.md"
    tp_text = tp.read_text(encoding="utf-8").strip() if tp.exists() else ""

    return {
        "sell_prices": sell_prices,
        "limited_stock": limited,
        "vendor_data_exists": vendor_lua_path.exists(),
        "vendor_data_matches_generator": bool(expected_lua) and actual_lua == expected_lua,
        "third_party_credits_present": bool(tp_text),
    }


# ---- G7.4: Companion zero-warning & Rego policy CI/Makefile gates -----------------------------------


def inspect_g7_4() -> dict:
    makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
    ci_yml = (ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8")

    return {
        "cargo_lock_exists": (COMPANION / "Cargo.lock").exists(),
        "makefile": {
            "has_check_policy": bool(re.search(r"^check-policy:", makefile, re.MULTILINE)),
            "check_runs_policy": "check-policy" in makefile and bool(
                re.search(r"^check:.*check-policy|^\t.*(?:check-policy|conftest|opa)", makefile, re.MULTILINE)
            ),
            "has_check_companion": bool(re.search(r"^check-companion:", makefile, re.MULTILINE)),
            "companion_denies_warnings": "-D warnings" in makefile,
            "check_runs_vendor_check": "gen_vendor_data.py --check" in makefile,
            "check_runs_money_check": "check-money.sh" in makefile,
            "test_runs_contract": "test_contract.lua" in makefile,
        },
        "ci": {
            "runs_make_check": "make check" in ci_yml,
            "runs_make_mutate": "make mutate" in ci_yml,
            "runs_policy_gate": ("conftest" in ci_yml or "check-policy" in ci_yml or "setup-opa" in ci_yml),
            "runs_cargo_test_locked": "cargo test --locked" in ci_yml,
            "denies_rust_warnings": "-D warnings" in ci_yml,
        },
    }


def inspect_trading() -> dict:
    output = subprocess.check_output(
        ["luajit", "tools/trading_observations.lua"], cwd=ROOT, text=True, timeout=10,
    )
    facts = {}
    for line in output.splitlines():
        name, value = line.split("\t")
        if name in facts:
            raise ValueError(f"Duplicate trading observation: {name}")
        facts[name] = json.loads(value)
    return facts


def inspect_foundation() -> dict:
    makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
    targets = {}
    for target in ("ci", "test-full", "integration", "foundation", "test-ct", "plan"):
        match = re.search(rf"^{target}:([^\n]*)(?:\n\t[^\n]*)*", makefile, re.MULTILINE)
        targets[target] = match.group(0).splitlines() if match else []
    mutation = ast.parse((ROOT / "tools/mutate_rules.py").read_text(encoding="utf-8"))
    timeouts = [
        next((kw.value.value for kw in call.keywords
              if kw.arg == "timeout" and isinstance(kw.value, ast.Constant)), None)
        for call in ast.walk(mutation)
        if isinstance(call, ast.Call) and ast.unparse(call.func) == "subprocess.run"
    ]
    return {
        "mutation_timeouts": timeouts,
        "targets": targets,
        "workflow": (ROOT / ".github/workflows/ci.yml").read_text(encoding="utf-8"),
        "plan": (ROOT / "plans/sellthat.foundation.yaml").read_text(encoding="utf-8"),
    }


def collect_all() -> dict:
    return {
        "schema_version": 1,
        "g1_11": inspect_g1_11(),
        "g1_12": inspect_g1_12(),
        "g2_10": inspect_g2_10(),
        "g2_11": inspect_trading(),
        "g4_7": inspect_g4_7(),
        "g5_10": inspect_g5_10(),
        "g6_8": inspect_g6_8(),
        "g6_9": inspect_foundation(),
        "g6_10": library_pins.observations(),
        "g7_1": inspect_g7_1(),
        "g7_2": inspect_g7_2(),
        "g7_3": inspect_g7_3(),
        "g7_4": inspect_g7_4(),
    }


def main() -> None:
    ap = argparse.ArgumentParser(description="Emit JSON repository facts for OPA/Conftest guardrail policies.")
    ap.add_argument("-o", "--output", help="Output JSON path (defaults to stdout)")
    args = ap.parse_args()

    doc = collect_all()
    rendered = json.dumps(doc, indent=2, sort_keys=True) + "\n"
    if args.output:
        out_path = Path(args.output)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out_path.write_text(rendered, encoding="utf-8")
    else:
        sys.stdout.write(rendered)


if __name__ == "__main__":
    main()
