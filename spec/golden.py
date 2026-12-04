#!/usr/bin/env python3
"""Reference implementation of the deterministic 100,000-row dataset."""

MASK = 0xFFFFFFFF
SEED = 0x5EEDBEEF
GOLDEN = 0x9E3779B9

PALETTE = [
    "#2563EB", "#0891B2", "#059669", "#16A34A",
    "#CA8A04", "#EA580C", "#DC2626", "#DB2777",
    "#9333EA", "#4F46E5", "#0D9488", "#475569",
]

FIRST = [
    "Aria", "Ben", "Clara", "David", "Elena", "Felix", "Grace", "Henry",
    "Iris", "Jack", "Maya", "Noah", "Priya", "Leo", "Sofia", "Omar",
]
LAST = [
    "Patel", "Kim", "Rivera", "Chen", "Okafor", "Novak", "Silva", "Brooks",
    "Sato", "Meyer", "Hassan", "Lind", "Costa", "Walsh", "Park", "Diaz",
]
TOPIC = [
    "Release Notes", "Build Pipeline", "Design Tokens", "Memory Profile",
    "Scroll Physics", "Layout Engine", "Shader Cache", "Window State",
    "Font Metrics", "Frame Pacing", "Asset Bundle", "Thread Pool",
    "Event Loop", "IPC Bridge", "Text Shaping", "Menu Actions",
]
DETAIL = [
    "Updated draft", "Merged branch", "Reviewed diff", "Added benchmark",
    "Fixed regression", "Verified capture", "Triaged issue", "Closed milestone",
    "Pinned version", "Exported trace", "Tuned buffer", "Cleaned cache",
    "Synced schema", "Checked layout", "Logged sample", "Tagged build",
]
CHANNEL = [
    "#desktop", "#rendering", "#perf", "#releases",
    "#design", "#infra", "#platform", "#core",
    "#qa", "#tooling", "#runtime", "#graphics",
    "#ui-kit", "#systems", "#triage", "#docs",
]


def hash32(x: int) -> int:
    x &= MASK
    x = ((x ^ (x >> 16)) * 0x85EBCA6B) & MASK
    x = ((x ^ (x >> 13)) * 0xC2B2AE35) & MASK
    return (x ^ (x >> 16)) & MASK


def make_row(i: int) -> dict:
    h1 = hash32(SEED ^ ((i * GOLDEN) & MASK))
    h2 = hash32((h1 + GOLDEN) & MASK)
    return {
        "id": i,
        "colorIndex": h1 % 12,
        "color": PALETTE[h1 % 12],
        "title": f"{FIRST[(h1 >> 4) & 15]} {LAST[(h1 >> 8) & 15]} — {TOPIC[(h1 >> 12) & 15]} #{i}",
        "subtitle": f"{DETAIL[h2 & 15]} in {CHANNEL[(h2 >> 4) & 15]} · rev {(h2 >> 24) & 63}",
        "time": f"{(h2 >> 8) % 24:02d}:{(h2 >> 16) % 60:02d}",
    }


if __name__ == "__main__":
    for idx in (0, 1, 2, 42, 99999):
        print(make_row(idx))
