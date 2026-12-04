export type BenchMode =
  | 'interactive'
  | 'startup'
  | 'lifecycle'
  | 'scroll'
  | 'update'
  | 'mount'
  | 'screenshot'

export interface BenchConfig {
  framework: string
  mode: BenchMode
  warmupS: number
  idleS: number
  scrollS: number
  scrollSpeed: number
  cooldownS: number
  updateS: number
  mountReps: number
  mountPauseMs: number
  screenshotPath: string
  burnMs: number
  holdMs: number
}

export interface BenchHostBridge {
  getConfig(): Promise<BenchConfig>
  emit(payload: Record<string, unknown>): void
  writeOutput(payload: Record<string, unknown>): Promise<void>
  captureScreenshot(path: string): Promise<{ width: number; height: number } | null>
  quit(): void
}

declare global {
  interface Window {
    __BENCH_ELECTRON__?: BenchHostBridge
    __TAURI_INTERNALS__?: {
      invoke: <T = unknown>(cmd: string, args?: Record<string, unknown>) => Promise<T>
    }
    __BENCH_ELECTROBUN__?: BenchHostBridge
  }
}

const DEFAULT_CONFIG: BenchConfig = {
  framework: 'web',
  mode: 'interactive',
  warmupS: 10,
  idleS: 30,
  scrollS: 10,
  scrollSpeed: 4000,
  cooldownS: 10,
  updateS: 5,
  mountReps: 10,
  mountPauseMs: 400,
  screenshotPath: 'screenshot.png',
  burnMs: 0,
  holdMs: 300,
}

export function resolveHostBridge(): BenchHostBridge {
  if (window.__BENCH_ELECTRON__) {
    return window.__BENCH_ELECTRON__
  }
  if (window.__BENCH_ELECTROBUN__) {
    return window.__BENCH_ELECTROBUN__
  }
  if (window.__TAURI_INTERNALS__) {
    const invoke = window.__TAURI_INTERNALS__.invoke
    return {
      getConfig: () => invoke<BenchConfig>('bench_get_config'),
      emit: (payload) => {
        void invoke('bench_emit', { payload })
      },
      writeOutput: (payload) => invoke<void>('bench_write_output', { payload }),
      captureScreenshot: (path) =>
        invoke<{ width: number; height: number } | null>('bench_capture_screenshot', { path }),
      quit: () => {
        void invoke('bench_quit')
      },
    }
  }
  return {
    getConfig: async () => DEFAULT_CONFIG,
    emit: (payload) => console.log(JSON.stringify(payload)),
    writeOutput: async () => {},
    captureScreenshot: async () => null,
    quit: () => {},
  }
}
