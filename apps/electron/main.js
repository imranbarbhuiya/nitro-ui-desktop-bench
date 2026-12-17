const { app, BrowserWindow, ipcMain, Menu, nativeTheme } = require('electron')
const fs = require('node:fs')
const path = require('node:path')

function numEnv(name, fallback) {
  const raw = process.env[name]
  if (!raw) return fallback
  const n = Number(raw)
  return Number.isFinite(n) ? n : fallback
}

const config = {
  framework: 'electron',
  mode: process.env.BENCH_MODE || 'interactive',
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

const eventsFile = process.env.BENCH_EVENTS_FILE || ''
const outFile = process.env.BENCH_OUT_FILE || ''
const noActivate = process.env.BENCH_NO_ACTIVATE === '1' || config.mode === 'screenshot'

let eventsFd = null
if (eventsFile) {
  fs.mkdirSync(path.dirname(eventsFile), { recursive: true })
  eventsFd = fs.openSync(eventsFile, 'a')
}

function emitEvent(payload) {
  const tsNs = Number(process.hrtime.bigint())
  const obj = { ...payload, ts_ns: payload.ts_ns ?? tsNs }
  const line = `${JSON.stringify(obj)}\n`
  process.stdout.write(line)
  if (eventsFd !== null) {
    fs.writeSync(eventsFd, line)
    fs.fsyncSync(eventsFd)
  }
}

let mainWindow = null

const isWindows = process.platform === 'win32'

if (isWindows) {
  // Windows puts the default menu inside the window (macOS shows it in the system menu bar); Electron's performance
  // guide says to drop it when the app does not need it.
  Menu.setApplicationMenu(null)
}

app.whenReady().then(() => {
  nativeTheme.themeSource = 'light'

  mainWindow = new BrowserWindow({
    width: 1100,
    height: 700,
    useContentSize: true,
    resizable: false,
    title: 'Desktop Bench (electron)',
    backgroundColor: '#FFFFFF',
    show: !noActivate,
    webPreferences: {
      preload: path.join(__dirname, 'preload.js'),
      contextIsolation: true,
      sandbox: true,
      nodeIntegration: false,
      devTools: false,
      backgroundThrottling: !noActivate,
    },
  })

  if (isWindows) {
    // A non-resizable window with useContentSize comes out taller than asked on Windows; set the content size again.
    mainWindow.setContentSize(1100, 700)
  }
  mainWindow.center()
  if (noActivate) {
    mainWindow.showInactive()
  }

  void mainWindow.loadFile(path.join(__dirname, 'web-dist', 'index.html'))

  mainWindow.on('closed', () => {
    mainWindow = null
  })
})

ipcMain.handle('bench:get-config', () => config)

ipcMain.on('bench:event', (_event, payload) => {
  emitEvent(payload || {})
})

ipcMain.handle('bench:write-output', (_event, payload) => {
  if (!outFile) return
  fs.mkdirSync(path.dirname(outFile), { recursive: true })
  fs.writeFileSync(outFile, JSON.stringify(payload))
})

ipcMain.handle('bench:capture-screenshot', async (_event, filePath) => {
  if (!mainWindow) return null
  const image = await mainWindow.webContents.capturePage()
  const png = image.toPNG()
  fs.mkdirSync(path.dirname(filePath), { recursive: true })
  fs.writeFileSync(filePath, png)
  const width = png.length >= 24 ? png.readUInt32BE(16) : image.getSize().width
  const height = png.length >= 24 ? png.readUInt32BE(20) : image.getSize().height
  return { width, height }
})

ipcMain.on('bench:quit', () => {
  if (eventsFd !== null) {
    try { fs.closeSync(eventsFd) } catch {}
    eventsFd = null
  }
  app.quit()
})

app.on('window-all-closed', () => {
  app.quit()
})
