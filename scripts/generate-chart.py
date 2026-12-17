#!/usr/bin/env python3
"""Generate a self-contained small-multiples SVG (and optional PNG) from benchmark results.

Uses Python standard library only and system fonts only (no network fonts or external services).
"""

from __future__ import annotations

import argparse
import html
import json
import math
import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any, Callable


FONT_SANS = '-apple-system, BlinkMacSystemFont, "SF Pro Text", "Helvetica Neue", Arial, sans-serif'
FONT_MONO = 'ui-monospace, "SF Mono", Menlo, Monaco, monospace'

FRIENDLY_NAMES = {
    "appkit": "AppKit",
    "swiftui": "SwiftUI (LazyVStack)",
    "swiftui-list": "SwiftUI (List)",
    "swiftui-lazyvstack": "SwiftUI (LazyVStack)",
    "nitro-ui": "NitroUI",
    "electron": "Electron",
    "tauri": "Tauri 2",
    "gpui": "GPUI",
    "rune": "Rune",
    "electrobun": "Electrobun",
    "winui": "WinUI 3",
    "wpf": "WPF",
    "react-native-windows": "React Native Windows",
}


def esc(text: str) -> str:
    return html.escape(str(text), quote=True)


def get_median(entry: dict[str, Any], key: str) -> float | None:
    obj = entry.get(key)
    if isinstance(obj, dict):
        v = obj.get("median")
        if isinstance(v, (int, float)) and math.isfinite(v):
            return float(v)
    elif isinstance(obj, (int, float)) and math.isfinite(obj):
        return float(obj)
    return None


def is_runtime_shaders(entry: dict[str, Any], meta: dict[str, Any]) -> bool:
    if entry.get("app") != "gpui":
        return False
    mode = meta.get("gpui_shader_mode")
    if isinstance(mode, str):
        return mode == "runtime_shaders"
    disp = str(entry.get("displayLabel", ""))
    if "runtime_shaders" in disp:
        return True
    # Older smoke results recorded runtime_shaders under versions.apps.gpui.features
    gpui_ver = meta.get("versions", {}).get("apps", {}).get("gpui", {})
    features = str(gpui_ver.get("features", ""))
    return "runtime_shaders" in features


def label_for(entry: dict[str, Any], meta: dict[str, Any]) -> str:
    app_id = str(entry.get("app", "unknown"))
    base = FRIENDLY_NAMES.get(app_id, app_id)
    if is_runtime_shaders(entry, meta):
        return f"{base} [runtime_shaders]"
    return base


def is_webkit_60hz(entry: dict[str, Any], display_fps: int) -> bool:
    if display_fps <= 70:
        return False
    fps = get_median(entry, "scrollEffectiveFps")
    if entry.get("app") in ("tauri", "electrobun") and (fps is None or fps < display_fps * 0.75):
        return True
    return False


def fmt_size_mb(mb: float) -> str:
    if mb < 1.0:
        return f"{mb * 1024.0:.0f} KB"
    if mb < 10.0:
        return f"{mb:.2f} MB"
    return f"{mb:.1f} MB"


def nice_ceil(value: float) -> float:
    if value <= 0:
        return 1.0
    exp = math.floor(math.log10(value))
    mag = 10.0 ** exp
    frac = value / mag
    for step in (1.0, 1.2, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0, 8.0, 10.0):
        if frac <= step:
            return step * mag
    return 10.0 * mag


def build_svg(
    summaries: list[dict[str, Any]],
    meta: dict[str, Any],
    override_banner: str | None = None,
) -> tuple[str, int, int]:
    profile = str(meta.get("profile", "smoke"))
    cfg = meta.get("config", {})
    machine = meta.get("machine", {})
    preflight = meta.get("preflight", {})
    git_info = meta.get("git", {})
    windows = meta.get("platform") == "windows"
    platform_name = "Windows" if windows else "macOS"
    # Windows apps scroll in device-independent pixels (spec/WINDOWS.md), macOS apps in points.
    dist_unit = "DIP" if windows else "pt"

    display_fps = int(round(float(machine.get("display_max_fps", 60) or 60)))
    refresh_ms = float(machine.get("refresh_interval_ms", 1000.0 / max(1, display_fps)))
    idle_s = cfg.get("idle_s", 3)
    scroll_s = cfg.get("scroll_s", 3)
    scroll_speed = int(round(float(cfg.get("scroll_speed_pt_per_s", 4000) or 4000)))
    scroll_dist = int(round(float(scroll_s) * scroll_speed))
    update_s = cfg.get("update_s", 2)

    banner = override_banner or meta.get("banner_label")
    # The --ci preset sets a "CI VM" label; any other --label is a plain caption on a full run.
    if banner and "CI VM" in banner:
        banner_kind = "ci"
    elif profile != "full":
        banner_kind = "smoke"
    else:
        banner_kind = "label" if banner else None
    # On macOS only CI VMs mark apps unsupported; a hardware run says the app was not run.
    unsupported_text = "unsupported in CI VM" if banner_kind == "ci" or not windows else "not run (see footer)"
    if not banner and profile != "full":
        banner = (
            f"QUICK / SMOKE RUN ({profile}) — short sample durations; "
            + (
                "not final publication numbers. Run scripts/windows/run.sh full on an idle PC for full medians."
                if windows
                else "not final publication numbers. Run ./bench on an idle Mac for full medians."
            )
        )

    has_runtime_shaders = any(is_runtime_shaders(e, meta) for e in summaries)
    has_webkit_60 = any(is_webkit_60hz(e, display_fps) for e in summaries)
    eb_stub_bytes: int | None = None
    for e in summaries:
        if e.get("app") == "electrobun":
            sz = e.get("size") or {}
            if isinstance(sz.get("stubDiskBytes"), (int, float)):
                eb_stub_bytes = int(sz["stubDiskBytes"])

    # Panel definitions: (title, subtitle, extractor, formatter, options)
    # extractor returns (primary_value, secondary_peak_or_None, suffix_tag)
    def size_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        sz = e.get("size")
        if not isinstance(sz, dict) or sz.get("appDiskBytes") is None:
            return (None, None, "")
        mb = float(sz["appDiskBytes"]) / (1024.0 * 1024.0)
        tag = " †" if e.get("app") == "electrobun" else ""
        return (mb, None, tag)

    def start_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        v = get_median(e, "warmStartFirstFrameMs")
        ab = int(e.get("warmStartAborted", 0) or 0)
        tag = f" ({ab} timeout)" if ab > 0 and v is not None else ""
        return (v, None, tag)

    def mem_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        base = get_median(e, "memBaselineFootprintMB")
        peak = get_median(e, "memAfterScrollFootprintMB")
        if peak is not None and base is not None and peak < base:
            peak = base
        return (base, peak, "")

    def with_dwm(e: dict[str, Any], key: str, v: float | None) -> float | None:
        # Windows runs also record dwm.exe's CPU over the same windows; the faded bar is the app plus dwm.exe.
        w = get_median(e, key) if windows else None
        return w if (w is not None and v is not None and w > v) else None

    def idle_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        v = get_median(e, "idleCpuMs")
        return (v, with_dwm(e, "idleWithDwmCpuMs", v), "")

    def scroll_cpu_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        v = get_median(e, "scrollCpuMs")
        tag = " *60Hz" if (v is not None and is_webkit_60hz(e, display_fps)) else ""
        return (v, with_dwm(e, "scrollWithDwmCpuMs", v), tag)

    def scroll_p99_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        v = get_median(e, "scrollP99Ms")
        tag = " *60Hz" if (v is not None and is_webkit_60hz(e, display_fps)) else ""
        return (v, None, tag)

    def update_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        v = get_median(e, "updateCpuPer1kMs")
        return (v, with_dwm(e, "updateWithDwmCpuPer1kMs", v), "")

    def mount_ext(e: dict[str, Any]) -> tuple[float | None, float | None, str]:
        return (get_median(e, "mountMs"), None, "")

    has_dwm = windows and any(get_median(e, "scrollWithDwmCpuMs") is not None for e in summaries)
    dwm_note = " · faded = + dwm.exe" if has_dwm else ""

    PanelDef = dict[str, Any]
    panels: list[PanelDef] = [
        {
            "key": "size",
            "title": "A. App Size (on disk)",
            "subtitle": "Whole Release folder, on disk · lower is better" if windows else "Unpacked .app via du -sk · lower is better",
            "ext": size_ext,
            "fmt": lambda v, p, tag: f"{fmt_size_mb(v)}{tag}",
            "unit": "MB",
        },
        {
            "key": "warm_start",
            "title": "B. Warm Start (first frame)",
            "subtitle": f"{'CreateProcess' if windows else 'posix_spawn'} → visible rows (run 0 dropped) · lower is better",
            "ext": start_ext,
            "fmt": lambda v, p, tag: f"{v:.1f} ms{tag}",
            "unit": "ms",
        },
        {
            "key": "memory",
            "title": "C. Memory (private working set)" if windows else "C. Memory (physical footprint)",
            "subtitle": "All owned procs · solid = baseline, faded = after-scroll · lower is better",
            "ext": mem_ext,
            "fmt": lambda v, p, tag: (
                f"{v:.1f} MB (↑{p:.0f})" if (p is not None and p - v >= 5.0) else f"{v:.1f} MB"
            ),
            "unit": "MB",
        },
        {
            "key": "idle_cpu",
            "title": "D. Idle CPU",
            "subtitle": f"Total user+sys over {idle_s:g} s idle{dwm_note} · lower is better",
            "ext": idle_ext,
            "fmt": lambda v, p, tag: f"{v:.1f} ms{tag}" + (f" (↑{p:.0f})" if p is not None else ""),
            "unit": "ms",
        },
        {
            "key": "scroll_cpu",
            "title": "E. Scroll CPU",
            "subtitle": f"{scroll_dist:,} {dist_unit} @ {scroll_speed:,} {dist_unit}/s ({scroll_s:g} s){dwm_note} · lower is better",
            "ext": scroll_cpu_ext,
            "fmt": lambda v, p, tag: (f"{v:.0f} ms{tag}" if v >= 100 else f"{v:.1f} ms{tag}") + (f" (↑{p:.0f})" if p is not None else ""),
            "unit": "ms",
        },
        {
            "key": "scroll_p99",
            "title": "E2. Scroll Frame Interval p99",
            "subtitle": f"Inter-frame time (display {display_fps} Hz = {refresh_ms:.2f} ms) · lower is better",
            "ext": scroll_p99_ext,
            "fmt": lambda v, p, tag: f"{v:.2f} ms{tag}",
            "unit": "ms",
            "ref_lines": (
                [(refresh_ms, f"{display_fps} Hz ({refresh_ms:.1f}ms)"), (16.667, "60 Hz")]
                if display_fps > 70
                else [(refresh_ms, f"{display_fps} Hz ({refresh_ms:.1f}ms)")]
            ),
        },
        {
            "key": "update_cpu",
            "title": "F. Update CPU (per 1,000 ticks)",
            "subtitle": f"Header counter tick/frame ({update_s:g} s), FPS-normalized{dwm_note} · lower is better",
            "ext": update_ext,
            "fmt": lambda v, p, tag: f"{v:,.0f} ms{tag}" + (f" (↑{p:,.0f})" if p is not None else ""),
            "unit": "ms",
        },
        {
            "key": "mount_2k",
            "title": "G. Mount 2,000 Rows",
            "subtitle": "Non-virtualized overlay click → frame (rep 0 dropped) · lower is better",
            "ext": mount_ext,
            "fmt": lambda v, p, tag: f"{v:.1f} ms{tag}",
            "unit": "ms",
        },
    ]

    # Layout dimensions
    width = 1320
    outer_pad = 28
    gap_x = 22
    gap_y = 18
    cols = 2
    rows_grid = 4
    panel_w = (width - outer_pad * 2 - gap_x) // cols  # 621

    n_apps = max(1, len(summaries))
    bar_row_h = 28
    bar_h = 18
    panel_hdr_h = 50
    panel_ftr_h = 18
    panel_h = panel_hdr_h + n_apps * bar_row_h + panel_ftr_h

    header_h = 74
    banner_h = 36 if banner else 0
    banner_gap = 14 if banner else 0
    top_y = outer_pad + header_h + banner_h + banner_gap

    grid_h = rows_grid * panel_h + (rows_grid - 1) * gap_y

    # Build footnote lines
    footnotes: list[str] = []
    if has_webkit_60:
        footnotes.append(
            f"* WKWebView (Tauri, Electrobun) caps requestAnimationFrame at 60 Hz (~16.67 ms) on {display_fps} Hz displays "
            "and quantizes performance.now() to 1 ms."
        )
    if any(e.get("app") == "electrobun" for e in summaries):
        if eb_stub_bytes:
            stub_mb = eb_stub_bytes / (1024.0 * 1024.0)
            footnotes.append(
                f"† Electrobun size shows the unpacked installed .app (includes bundled Bun); "
                f"pre-extraction zstd self-extractor stub is {stub_mb:.2f} MB."
            )
        else:
            footnotes.append(
                "† Electrobun size shows the unpacked installed .app after first-launch zstd self-extraction (pre-extraction stub ~32.3 MB)."
            )
    if has_runtime_shaders:
        footnotes.append(
            "▲ GPUI [runtime_shaders]: non-default runtime shader build (Xcode MetalToolchain missing; install via xcodebuild -downloadComponent MetalToolchain)."
        )
    if any(e.get("unsupported") for e in summaries):
        footnotes.append(
            "Unsupported apps are shown at the bottom of each panel and excluded from best-value highlighting."
        )
        if windows and banner_kind != "ci":
            for e in summaries:
                reason = e.get("unsupportedReason")
                if e.get("unsupported") and reason:
                    footnotes.append(f"{label_for(e, meta)}: {reason}.")
    footnotes.append(
        "Lower is better in every panel. Bars are sorted lowest-to-highest per panel. NitroUI is highlighted for visual tracking across panels."
    )

    footer_line_h = 16
    footer_h = 48 + len(footnotes) * footer_line_h
    height = top_y + grid_h + 20 + footer_h + outer_pad

    # Colors (light card theme with solid background, crisp in both light & dark contexts)
    c_bg = "#F8FAFC"
    c_border = "#CBD5E1"
    c_card = "#FFFFFF"
    c_card_border = "#E2E8F0"
    c_ink = "#0F172A"
    c_sub = "#475569"
    c_muted = "#64748B"
    c_grid = "#E2E8F0"
    c_track = "#F1F5F9"
    c_best = "#059669"
    c_best_text = "#047857"
    c_nitro = "#4F46E5"
    c_nitro_text = "#3730A3"
    c_other = "#64748B"
    c_warn_bar = "#D97706"

    parts: list[str] = []
    parts.append(
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
        f'viewBox="0 0 {width} {height}" role="img" aria-label="{platform_name} Desktop Framework Benchmark Chart">'
    )
    parts.append(
        "<defs>"
        '<pattern id="nitroBestStripe" width="8" height="8" patternUnits="userSpaceOnUse" patternTransform="rotate(45)">'
        f'<rect width="8" height="8" fill="{c_nitro}"/>'
        f'<rect width="3" height="8" fill="{c_best}"/>'
        "</pattern>"
        "</defs>"
    )

    # Full-bleed solid background so dark-mode viewers never show transparent corners
    parts.append(f'<rect x="0" y="0" width="{width}" height="{height}" fill="{c_bg}"/>')
    parts.append(
        f'<rect x="1" y="1" width="{width - 2}" height="{height - 2}" rx="12" '
        f'fill="{c_bg}" stroke="{c_border}" stroke-width="1.5"/>'
    )

    # Header
    hx = outer_pad
    hy = outer_pad
    parts.append(
        f'<text x="{hx}" y="{hy + 26}" font-family=\'{FONT_SANS}\' font-size="24" font-weight="700" fill="{c_ink}">'
        f"{platform_name} Desktop Framework Benchmark</text>"
    )
    parts.append(
        f'<text x="{hx}" y="{hy + 47}" font-family=\'{FONT_SANS}\' font-size="13" fill="{c_sub}">'
        "100,000-row virtualized list &amp; 2,000-row non-virtualized mount · Release builds · lower is better in all panels</text>"
    )

    # Legend (top right)
    leg_y = hy + 22
    leg_items = [
        (c_best, "Best in panel", False),
        (c_nitro, "NitroUI", False),
        (c_other, "Other framework", False),
    ]
    if has_runtime_shaders:
        leg_items.append((c_warn_bar, "Non-default shader build", False))
    cur_x = width - outer_pad
    for color, text, _ in reversed(leg_items):
        tw = len(text) * 6.8 + 26
        cur_x -= tw
        parts.append(
            f'<rect x="{cur_x:.1f}" y="{leg_y - 10}" width="12" height="12" rx="3" fill="{color}"/>'
        )
        parts.append(
            f'<text x="{cur_x + 17:.1f}" y="{leg_y}" font-family=\'{FONT_SANS}\' font-size="11.5" font-weight="500" fill="{c_ink}">'
            f"{esc(text)}</text>"
        )
        cur_x -= 14

    # Profile pill right below legend
    pill_text = f"profile: {profile}"
    pill_w = len(pill_text) * 6.6 + 18
    pill_x = width - outer_pad - pill_w
    pill_fill = "#DCFCE7" if profile == "full" else "#FEF3C7"
    pill_stroke = "#86EFAC" if profile == "full" else "#FCD34D"
    pill_ink = "#166534" if profile == "full" else "#92400E"
    parts.append(
        f'<rect x="{pill_x:.1f}" y="{hy + 32}" width="{pill_w:.1f}" height="21" rx="10.5" '
        f'fill="{pill_fill}" stroke="{pill_stroke}" stroke-width="1"/>'
    )
    parts.append(
        f'<text x="{pill_x + pill_w / 2:.1f}" y="{hy + 46}" text-anchor="middle" '
        f'font-family=\'{FONT_MONO}\' font-size="10.5" font-weight="600" fill="{pill_ink}">{esc(pill_text)}</text>'
    )

    # Optional banner: a warning for CI VM or smoke runs, a plain caption for other labels
    if banner:
        by = outer_pad + header_h - 4
        bfill, bstroke, bink = {
            "ci": ("#FEE2E2", "#FCA5A5", "#991B1B"),
            "smoke": ("#FEF3C7", "#F59E0B", "#92400E"),
        }.get(banner_kind, ("#F1F5F9", "#CBD5E1", "#334155"))
        banner_text = esc(banner) if banner_kind == "label" else f"⚠ {esc(banner)}"
        parts.append(
            f'<rect x="{outer_pad}" y="{by}" width="{width - outer_pad * 2}" height="{banner_h}" rx="7" '
            f'fill="{bfill}" stroke="{bstroke}" stroke-width="1.2"/>'
        )
        parts.append(
            f'<text x="{width / 2:.1f}" y="{by + 22}" text-anchor="middle" '
            f'font-family=\'{FONT_SANS}\' font-size="12.5" font-weight="600" fill="{bink}">'
            f"{banner_text}</text>"
        )

    # Panels
    label_col_w = 178
    value_col_w = 148
    pad_left = 14
    pad_right = 14
    track_x_rel = pad_left + label_col_w
    track_w = panel_w - track_x_rel - value_col_w - pad_right  # ~267 px

    for idx, pdef in enumerate(panels):
        col = idx % cols
        row = idx // cols
        px = outer_pad + col * (panel_w + gap_x)
        py = top_y + row * (panel_h + gap_y)

        # Card
        parts.append(
            f'<rect x="{px}" y="{py}" width="{panel_w}" height="{panel_h}" rx="9" '
            f'fill="{c_card}" stroke="{c_card_border}" stroke-width="1"/>'
        )
        # Title & subtitle
        parts.append(
            f'<text x="{px + 16}" y="{py + 23}" font-family=\'{FONT_SANS}\' font-size="14" font-weight="700" fill="{c_ink}">'
            f"{esc(pdef['title'])}</text>"
        )
        parts.append(
            f'<text x="{px + 16}" y="{py + 39}" font-family=\'{FONT_SANS}\' font-size="10.8" fill="{c_muted}">'
            f"{esc(pdef['subtitle'])}</text>"
        )

        # Gather items & sort ascending (lowest/best at top, missing/unsupported at bottom)
        ext: Callable[[dict[str, Any]], tuple[float | None, float | None, str]] = pdef["ext"]
        rows_data: list[dict[str, Any]] = []
        for e in summaries:
            unsup = bool(e.get("unsupported"))
            if unsup and pdef["key"] != "size":
                val, peak, tag = (None, None, "")
            else:
                val, peak, tag = ext(e)
            rows_data.append({
                "entry": e,
                "app": str(e.get("app", "")),
                "label": label_for(e, meta),
                "val": val,
                "peak": peak,
                "tag": tag,
                "unsupported": unsup,
                "is_nitro": e.get("app") == "nitro-ui",
                "is_rs": is_runtime_shaders(e, meta),
            })

        rows_data.sort(key=lambda r: (
            1 if r["unsupported"] else 0,
            1 if r["val"] is None else 0,
            r["val"] if r["val"] is not None else float("inf"),
            r["label"],
        ))

        valid_vals = [r["val"] for r in rows_data if r["val"] is not None and not r["unsupported"]]
        best_val = min(valid_vals) if valid_vals else None
        max_candidates = [r["val"] for r in rows_data if r["val"] is not None]
        max_candidates += [r["peak"] for r in rows_data if r["peak"] is not None]
        ref_lines: list[tuple[float, str]] = pdef.get("ref_lines", [])
        for rv, _ in ref_lines:
            max_candidates.append(rv)
        raw_max = max(max_candidates) if max_candidates else 1.0
        scale_max = nice_ceil(raw_max * 1.04)

        plot_x = px + track_x_rel
        plot_top = py + panel_hdr_h
        plot_bottom = plot_top + n_apps * bar_row_h

        # Vertical gridlines (0%, 25%, 50%, 75%, 100%)
        for frac in (0.0, 0.25, 0.5, 0.75, 1.0):
            gx = plot_x + frac * track_w
            stroke = "#CBD5E1" if frac == 0.0 else c_grid
            dash = "" if frac == 0.0 else ' stroke-dasharray="2,3"'
            parts.append(
                f'<line x1="{gx:.1f}" y1="{plot_top - 2}" x2="{gx:.1f}" y2="{plot_bottom}" '
                f'stroke="{stroke}" stroke-width="1"{dash}/>'
            )

        # Rows
        for ridx, r in enumerate(rows_data):
            ry = plot_top + ridx * bar_row_h
            bar_y = ry + (bar_row_h - bar_h) / 2.0
            mid_y = ry + bar_row_h / 2.0 + 4.0

            # Subtle highlight strip behind NitroUI row so eye locks onto it immediately
            if r["is_nitro"]:
                parts.append(
                    f'<rect x="{px + 8}" y="{ry + 1}" width="{panel_w - 16}" height="{bar_row_h - 2}" '
                    'rx="4" fill="#EEF2FF"/>'
                )

            # Label
            lbl_color = c_nitro_text if r["is_nitro"] else (c_muted if r["unsupported"] else c_ink)
            lbl_weight = "700" if r["is_nitro"] else "500"
            lbl_size = "10.2" if len(r["label"]) > 20 else "11.3"
            label_text = f"◆ {r['label']}" if r["is_nitro"] else r["label"]
            parts.append(
                f'<text x="{plot_x - 8}" y="{mid_y:.1f}" text-anchor="end" '
                f'font-family=\'{FONT_SANS}\' font-size="{lbl_size}" font-weight="{lbl_weight}" fill="{lbl_color}">'
                f"{esc(label_text)}</text>"
            )

            # Track background
            parts.append(
                f'<rect x="{plot_x}" y="{bar_y:.1f}" width="{track_w}" height="{bar_h}" rx="3.5" fill="{c_track}"/>'
            )

            val = r["val"]
            peak = r["peak"]
            if r["unsupported"] and val is None:
                parts.append(
                    f'<rect x="{plot_x + 0.5}" y="{bar_y + 0.5:.1f}" width="{track_w - 1}" height="{bar_h - 1}" '
                    'rx="3" fill="none" stroke="#CBD5E1" stroke-dasharray="3,3"/>'
                )
                parts.append(
                    f'<text x="{plot_x + 8}" y="{mid_y - 0.5:.1f}" '
                    f'font-family=\'{FONT_MONO}\' font-size="9.6" fill="{c_muted}">{unsupported_text}</text>'
                )
                continue

            if val is None:
                parts.append(
                    f'<text x="{plot_x + 8}" y="{mid_y - 0.5:.1f}" '
                    f'font-family=\'{FONT_MONO}\' font-size="9.8" fill="{c_muted}">n/a</text>'
                )
                continue

            is_best = best_val is not None and not r["unsupported"] and abs(val - best_val) <= max(1e-9, best_val * 1e-4)
            bw = max(3.0, (val / scale_max) * track_w)

            if r["is_nitro"] and is_best:
                bar_fill = "url(#nitroBestStripe)"
                val_color = c_nitro_text
            elif r["is_nitro"]:
                bar_fill = c_nitro
                val_color = c_nitro_text
            elif is_best:
                bar_fill = c_best
                val_color = c_best_text
            elif r["is_rs"]:
                bar_fill = c_warn_bar
                val_color = "#B45309"
            else:
                bar_fill = c_other
                val_color = c_ink

            # Secondary faded bar for memory after-scroll peak
            if peak is not None and peak > val:
                pw = max(bw, (peak / scale_max) * track_w)
                peak_color = c_nitro if r["is_nitro"] else (c_best if is_best else (c_warn_bar if r["is_rs"] else "#64748B"))
                parts.append(
                    f'<rect x="{plot_x}" y="{bar_y:.1f}" width="{pw:.1f}" height="{bar_h}" '
                    f'rx="3.5" fill="{peak_color}" opacity="0.24"/>'
                )
                parts.append(
                    f'<line x1="{plot_x + pw:.1f}" y1="{bar_y + 1:.1f}" x2="{plot_x + pw:.1f}" y2="{bar_y + bar_h - 1:.1f}" '
                    f'stroke="{peak_color}" stroke-width="1.6" opacity="0.8"/>'
                )

            # Primary bar
            parts.append(
                f'<rect x="{plot_x}" y="{bar_y:.1f}" width="{bw:.1f}" height="{bar_h}" rx="3.5" fill="{bar_fill}"/>'
            )

            # Best stroke outline if NitroUI is also best
            if r["is_nitro"] and is_best:
                parts.append(
                    f'<rect x="{plot_x + 0.5}" y="{bar_y + 0.5:.1f}" width="{bw - 1:.1f}" height="{bar_h - 1:.1f}" '
                    f'rx="3" fill="none" stroke="{c_best}" stroke-width="1.2"/>'
                )

            # Value label (placed cleanly in value column right after track)
            val_str = pdef["fmt"](val, peak, r["tag"])
            val_x = plot_x + track_w + 8
            val_weight = "700" if (is_best or r["is_nitro"]) else "500"
            parts.append(
                f'<text x="{val_x:.1f}" y="{mid_y - 0.3:.1f}" '
                f'font-family=\'{FONT_MONO}\' font-size="10.4" font-weight="{val_weight}" fill="{val_color}">'
                f"{esc(val_str)}</text>"
            )

            # Subtle "best" pill at right edge of value column
            if is_best:
                bx = px + panel_w - 38
                parts.append(
                    f'<rect x="{bx}" y="{bar_y + 2:.1f}" width="29" height="{bar_h - 4:.1f}" rx="3" fill="#D1FAE5"/>'
                )
                parts.append(
                    f'<text x="{bx + 14.5:.1f}" y="{bar_y + bar_h - 5.2:.1f}" text-anchor="middle" '
                    f'font-family=\'{FONT_SANS}\' font-size="8.2" font-weight="700" fill="#065F46">BEST</text>'
                )

        # Reference lines drawn on top of bar tracks for visibility (e.g. 120 Hz / 60 Hz frame budget)
        for rv, rlabel in ref_lines:
            rx = plot_x + (rv / scale_max) * track_w
            parts.append(
                f'<line x1="{rx:.1f}" y1="{plot_top - 2}" x2="{rx:.1f}" y2="{plot_bottom + 2}" '
                'stroke="#0284C7" stroke-width="1.2" stroke-dasharray="4,3" opacity="0.85"/>'
            )
            parts.append(
                f'<text x="{rx:.1f}" y="{plot_bottom + 12}" text-anchor="middle" '
                f'font-family=\'{FONT_MONO}\' font-size="8.8" font-weight="600" fill="#0369A1">{esc(rlabel)}</text>'
            )

    # Footer
    fy = top_y + grid_h + 20
    parts.append(
        f'<rect x="{outer_pad}" y="{fy}" width="{width - outer_pad * 2}" height="{footer_h}" rx="8" '
        f'fill="#F1F5F9" stroke="{c_card_border}" stroke-width="1"/>'
    )

    model = machine.get("model", "unknown")
    cpu = machine.get("cpu", "unknown")
    cores = machine.get("cores", "?")
    mem_gb = machine.get("memory_gb", "?")
    arch = machine.get("arch", "arm64")
    os_ver = machine.get("os_version", "?")
    os_build = machine.get("os_build", "?")
    disp = machine.get("display_logical", "?")
    scale = int(round(float(machine.get("display_scale", 2) or 2)))
    power = preflight.get("power_source", "unknown")
    load1 = preflight.get("load_1m")
    load_txt = f"load_1m={float(load1):.2f}" if isinstance(load1, (int, float)) and load1 >= 0 else "load=n/a"
    thermal = preflight.get("thermal_state", "?")
    ts = str(meta.get("timestamp", ""))[:19].replace("T", " ") + (" UTC" if str(meta.get("timestamp", "")).endswith("Z") else "")
    commit = git_info.get("commit", "unknown")
    dirty = " (dirty)" if git_info.get("dirty") else ""

    if windows:
        gpu = machine.get("gpu", "?")
        scale_txt = f"{float(machine.get('display_scale', 1) or 1) * 100:.0f}%"
        meta_line_1 = (
            f"Machine: {cpu} ({cores} logical cores, {mem_gb} GB RAM) · {gpu} · "
            f"{os_ver} ({os_build}) · Display {disp} @{scale_txt} {display_fps} Hz"
        )
        meta_line_2 = (
            f"Run: {ts} · profile={profile} · power={power} · plan={preflight.get('power_plan', '?')} · git={commit}{dirty}"
        )
    else:
        meta_line_1 = (
            f"Machine: {model} · {cpu} ({cores} cores, {mem_gb} GB RAM, {arch}) · "
            f"macOS {os_ver} ({os_build}) · Display {disp} @{scale}x {display_fps} Hz"
        )
        meta_line_2 = (
            f"Run: {ts} · profile={profile} · power={power} · {load_txt} · thermal={thermal} · git={commit}{dirty}"
        )

    parts.append(
        f'<text x="{outer_pad + 16}" y="{fy + 20}" font-family=\'{FONT_MONO}\' font-size="10.2" font-weight="600" fill="{c_ink}">'
        f"{esc(meta_line_1)}</text>"
    )
    parts.append(
        f'<text x="{outer_pad + 16}" y="{fy + 36}" font-family=\'{FONT_MONO}\' font-size="9.8" fill="{c_sub}">'
        f"{esc(meta_line_2)}</text>"
    )
    for fidx, fn in enumerate(footnotes):
        parts.append(
            f'<text x="{outer_pad + 16}" y="{fy + 54 + fidx * footer_line_h}" '
            f'font-family=\'{FONT_SANS}\' font-size="10.0" fill="{c_muted}">{esc(fn)}</text>'
        )

    parts.append("</svg>\n")
    return "".join(parts), width, height


def render_png(svg_path: Path, png_path: Path, width: int, height: int, scale: int = 2) -> bool:
    script_dir = Path(__file__).resolve().parent
    swift_helper = script_dir / "svg-to-png.swift"
    cached_bin = script_dir.parent / "build" / "svg-to-png"

    # Prefer compiled Swift WKWebView snapshotter (zero external deps, crisp system fonts @ 2x)
    if swift_helper.exists() and shutil.which("swiftc"):
        try:
            need_build = (
                not cached_bin.exists()
                or cached_bin.stat().st_mtime < swift_helper.stat().st_mtime
            )
            if need_build:
                cached_bin.parent.mkdir(parents=True, exist_ok=True)
                subprocess.run(
                    [
                        "swiftc", "-O", "-j", "4",
                        str(swift_helper), "-o", str(cached_bin),
                        "-framework", "AppKit", "-framework", "WebKit",
                    ],
                    check=True,
                    capture_output=True,
                    text=True,
                )
            subprocess.run(
                [str(cached_bin), str(svg_path), str(png_path), str(width), str(height), str(scale)],
                check=True,
                capture_output=True,
                text=True,
                timeout=30,
            )
            if png_path.exists() and png_path.stat().st_size > 1024:
                return True
        except Exception as exc:
            print(f"Note: WebKit SVG->PNG helper failed ({exc}); trying fallback...", file=sys.stderr)

    # Fallback 1: rsvg-convert (if installed via Homebrew)
    rsvg = shutil.which("rsvg-convert")
    if rsvg:
        try:
            subprocess.run(
                [rsvg, "-w", str(width * scale), "-h", str(height * scale), "-o", str(png_path), str(svg_path)],
                check=True,
                capture_output=True,
                timeout=30,
            )
            if png_path.exists() and png_path.stat().st_size > 1024:
                return True
        except Exception:
            pass

    # Fallback 2: macOS qlmanage thumbnailer
    ql = shutil.which("qlmanage")
    if ql:
        try:
            tmp_dir = png_path.parent / ".ql-tmp"
            tmp_dir.mkdir(parents=True, exist_ok=True)
            size_px = max(width, height) * scale
            subprocess.run(
                [ql, "-t", "-s", str(size_px), "-o", str(tmp_dir), str(svg_path)],
                check=True,
                capture_output=True,
                timeout=30,
            )
            generated = tmp_dir / f"{svg_path.name}.png"
            if generated.exists():
                shutil.move(str(generated), str(png_path))
                shutil.rmtree(tmp_dir, ignore_errors=True)
                return True
            shutil.rmtree(tmp_dir, ignore_errors=True)
        except Exception:
            pass

    return False


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate SVG + PNG small-multiples benchmark chart.")
    ap.add_argument("results_dir", help="Directory containing summary.json and meta.json")
    ap.add_argument("--svg", help="Output SVG path (default: <results_dir>/chart.svg)")
    ap.add_argument("--png", help="Output PNG path (default: <results_dir>/chart.png)")
    ap.add_argument("--no-png", action="store_true", help="Skip PNG rendering")
    ap.add_argument("--scale", type=int, default=2, help="PNG backing scale factor (default: 2)")
    ap.add_argument("--banner", help="Override top banner text")
    args = ap.parse_args()

    res_dir = Path(args.results_dir)
    summary_path = res_dir / "summary.json"
    meta_path = res_dir / "meta.json"
    if not summary_path.exists():
        print(f"ERROR: missing {summary_path}", file=sys.stderr)
        return 1

    summaries = json.loads(summary_path.read_text(encoding="utf-8"))
    meta = json.loads(meta_path.read_text(encoding="utf-8")) if meta_path.exists() else {}

    svg_text, w, h = build_svg(summaries, meta, override_banner=args.banner)
    svg_out = Path(args.svg) if args.svg else (res_dir / "chart.svg")
    svg_out.parent.mkdir(parents=True, exist_ok=True)
    svg_out.write_text(svg_text, encoding="utf-8")
    print(f"Wrote {svg_out} ({w}x{h} pt)")

    if not args.no_png:
        png_out = Path(args.png) if args.png else (res_dir / "chart.png")
        png_out.parent.mkdir(parents=True, exist_ok=True)
        if render_png(svg_out, png_out, w, h, scale=max(1, args.scale)):
            print(f"Wrote {png_out} ({w * max(1, args.scale)}x{h * max(1, args.scale)} px)")
        else:
            print(f"WARNING: could not render PNG to {png_out} (SVG written successfully)", file=sys.stderr)
            return 2

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
