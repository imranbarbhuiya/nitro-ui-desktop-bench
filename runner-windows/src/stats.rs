//! The statistics of runner/main.swift (`computeStats`, `computeFrameStats`), unchanged.
use serde::Serialize;

#[derive(Clone, Debug, Serialize)]
pub struct DistStats {
    pub n: usize,
    pub median: f64,
    pub p95: f64,
    pub p99: f64,
    pub iqr: f64,
    pub min: f64,
    pub max: f64,
    pub mean: f64,
}

/// Linear interpolation between the closest ranks, like the macOS runner.
pub fn percentile(sorted: &[f64], p: f64) -> f64 {
    if sorted.is_empty() {
        return 0.0;
    }
    if sorted.len() == 1 {
        return sorted[0];
    }
    let idx = p * (sorted.len() - 1) as f64;
    let (lo, hi) = (idx.floor() as usize, idx.ceil() as usize);
    if lo == hi {
        return sorted[lo];
    }
    let frac = idx - lo as f64;
    sorted[lo] * (1.0 - frac) + sorted[hi] * frac
}

pub fn compute_stats(values: &[f64]) -> Option<DistStats> {
    let mut clean: Vec<f64> = values.iter().copied().filter(|v| v.is_finite()).collect();
    if clean.is_empty() {
        return None;
    }
    clean.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let mean = clean.iter().sum::<f64>() / clean.len() as f64;
    Some(DistStats {
        n: clean.len(),
        median: percentile(&clean, 0.50),
        p95: percentile(&clean, 0.95),
        p99: percentile(&clean, 0.99),
        iqr: percentile(&clean, 0.75) - percentile(&clean, 0.25),
        min: clean[0],
        max: clean[clean.len() - 1],
        mean,
    })
}

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FrameStats {
    pub count: usize,
    pub p50_ms: f64,
    pub p95_ms: f64,
    pub p99_ms: f64,
    pub max_ms: f64,
    pub refresh_interval_ms: f64,
    pub threshold15x_ms: f64,
    pub over15x_count: usize,
    pub over15x_pct: f64,
    pub effective_fps: f64,
}

pub fn compute_frame_stats(intervals_ms: &[f64], duration_ms: f64, refresh_interval_ms: f64) -> FrameStats {
    let mut sorted: Vec<f64> = intervals_ms.iter().copied().filter(|v| v.is_finite()).collect();
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let thresh = refresh_interval_ms * 1.5;
    let over = sorted.iter().filter(|&&v| v > thresh).count();
    let pct = if sorted.is_empty() { 0.0 } else { over as f64 * 100.0 / sorted.len() as f64 };
    let fps = if duration_ms > 0.0 { (intervals_ms.len() + 1) as f64 / (duration_ms / 1000.0) } else { 0.0 };
    FrameStats {
        count: sorted.len(),
        p50_ms: percentile(&sorted, 0.50),
        p95_ms: percentile(&sorted, 0.95),
        p99_ms: percentile(&sorted, 0.99),
        max_ms: sorted.last().copied().unwrap_or(0.0),
        refresh_interval_ms,
        threshold15x_ms: thresh,
        over15x_count: over,
        over15x_pct: pct,
        effective_fps: fps,
    }
}
