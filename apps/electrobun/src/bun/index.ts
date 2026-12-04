import { BrowserWindow, Utils } from 'electrobun/main'
import { dlopen, FFIType } from 'bun:ffi'
import fs from 'node:fs'
import path from 'node:path'

// CLOCK_MONOTONIC_RAW on macOS arm64/x86_64 = 4 (matches mach_continuous_time in ns).
const CLOCK_MONOTONIC_RAW = 4
const libSystem = dlopen('/usr/lib/libSystem.B.dylib', {
  clock_gettime_nsec_np: {
    args: [FFIType.i32],
    returns: FFIType.u64,
  },
})

function monotonicNowNs(): number {
  return Number(libSystem.symbols.clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW))
}

function numEnv(name: string, fallback: number): number {
  const raw = process.env[name]
  if (!raw) return fallback
  const n = Number(raw)
  return Number.isFinite(n) ? n : fallback
}

const mode = process.env.BENCH_MODE || 'interactive'
const noActivate = process.env.BENCH_NO_ACTIVATE === '1' || mode === 'screenshot'
const eventsFile = process.env.BENCH_EVENTS_FILE || ''
const outFile = process.env.BENCH_OUT_FILE || ''
const snapshotHelperPath = process.env.BENCH_EB_SNAPSHOT_DYLIB || ''

const config = {
  framework: 'electrobun',
  mode,
  warmupS: numEnv('BENCH_WARMUP_S', 10),
  idleS: numEnv('BENCH_IDLE_S', 30),
  scrollS: numEnv('BENCH_SCROLL_S', 10),
  scrollSpeed: numEnv('BENCH_SCROLL_SPEED', 4000),
  cooldownS: numEnv('BENCH_COOLDOWN_S', 10),
  updateS: numEnv('BENCH_UPDATE_S', 5),
  mountReps: Math.max(1, Math.trunc(numEnv('BENCH_MOUNT_REPS', 10))),
  mountPauseMs: Math.trunc(numEnv('BENCH_MOUNT_PAUSE_MS', 400)),
  screenshotPath: process.env.BENCH_SCREENSHOT_PATH || 'screenshot.png',
  burnMs: numEnv('BENCH_BURN_MS', 0),
  holdMs: Math.trunc(numEnv('BENCH_HOLD_MS', 300)),
}

let eventsFd: number | null = null
if (eventsFile) {
  fs.mkdirSync(path.dirname(eventsFile), { recursive: true })
  eventsFd = fs.openSync(eventsFile, 'a')
}

function emitEvent(payload: Record<string, unknown>) {
  const obj = { ...payload, ts_ns: payload.ts_ns ?? monotonicNowNs() }
  const line = `${JSON.stringify(obj)}\n`
  process.stdout.write(line)
  if (eventsFd !== null) {
    fs.writeSync(eventsFd, line)
    fs.fsyncSync(eventsFd)
  }
}

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
}

let server: ReturnType<typeof Bun.serve> | null = null

function quitApp() {
  if (eventsFd !== null) {
    try {
      fs.closeSync(eventsFd)
    } catch {}
    eventsFd = null
  }
  try {
    server?.stop(true)
  } catch {}
  try {
    Utils.quit()
  } catch {
    process.exit(0)
  }
  setTimeout(() => process.exit(0), 200)
}

server = Bun.serve({
  hostname: '127.0.0.1',
  port: 0,
  async fetch(req) {
    if (req.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: corsHeaders })
    }
    const url = new URL(req.url)
    if (url.pathname === '/config') {
      return new Response(JSON.stringify(config), {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }
    if (url.pathname === '/event') {
      const payload = (await req.json().catch(() => ({}))) as Record<string, unknown>
      emitEvent(payload)
      return new Response('ok', { headers: corsHeaders })
    }
    if (url.pathname === '/output') {
      const text = await req.text()
      if (outFile) {
        fs.mkdirSync(path.dirname(outFile), { recursive: true })
        fs.writeFileSync(outFile, text)
      }
      return new Response('ok', { headers: corsHeaders })
    }
    if (url.pathname === '/screenshot') {
      const body = (await req.json().catch(() => ({}))) as { path?: string }
      const target = body.path || config.screenshotPath
      let result: { width: number; height: number } | null = null
      if (snapshotHelperPath && fs.existsSync(snapshotHelperPath)) {
        try {
          const helper = dlopen(snapshotHelperPath, {
            eb_capture_front_wkwebview: {
              args: [FFIType.cstring, FFIType.ptr, FFIType.ptr],
              returns: FFIType.i32,
            },
          })
          const wBuf = new Int32Array(1)
          const hBuf = new Int32Array(1)
          const pathBytes = Buffer.from(`${target}\0`, 'utf8')
          const ok = helper.symbols.eb_capture_front_wkwebview(pathBytes, wBuf, hBuf)
          if (ok === 1) {
            result = { width: wBuf[0]!, height: hBuf[0]! }
          }
        } catch {}
      }
      return new Response(JSON.stringify(result), {
        headers: { ...corsHeaders, 'Content-Type': 'application/json' },
      })
    }
    if (url.pathname === '/quit') {
      setTimeout(quitApp, 10)
      return new Response('ok', { headers: corsHeaders })
    }
    return new Response('not found', { status: 404, headers: corsHeaders })
  },
})

const baseUrl = `http://127.0.0.1:${server.port}`
const preloadScript = `
(() => {
  const BASE = ${JSON.stringify(baseUrl)};
  const CFG = ${JSON.stringify(config)};
  window.__BENCH_ELECTROBUN__ = {
    getConfig: () => Promise.resolve(CFG),
    emit: (payload) => {
      try {
        fetch(BASE + '/event', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify(payload || {}),
          keepalive: true,
        });
      } catch {}
    },
    writeOutput: (payload) =>
      fetch(BASE + '/output', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(payload || {}),
      }).then(() => {}),
    captureScreenshot: (filePath) =>
      fetch(BASE + '/screenshot', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ path: filePath }),
      }).then((r) => r.json()).catch(() => null),
    quit: () => {
      try {
        fetch(BASE + '/quit', { method: 'POST', keepalive: true });
      } catch {}
    },
  };
})();
`

const mainWindow = new BrowserWindow({
  title: 'Desktop Bench (electrobun)',
  url: 'views://mainview/index.html',
  preload: preloadScript,
  renderer: 'native',
  activate: !noActivate,
  frame: {
    width: 1100,
    height: 700,
    x: 206,
    y: 140,
  },
  titleBarStyle: 'default',
})

void mainWindow
