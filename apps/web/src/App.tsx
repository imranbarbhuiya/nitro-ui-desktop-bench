import { memo, useCallback, useEffect, useRef, useState } from 'react'
import { useVirtualizer } from '@tanstack/react-virtual'
import { resolveHostBridge, type BenchConfig } from './bridge'
import { generateRows, MOUNT_LABELS, PALETTE, ROW_COUNT, ROW_HEIGHT, type BenchRow } from './data'

const ROWS: readonly BenchRow[] = generateRows(ROW_COUNT)
const BRIDGE = resolveHostBridge()

type CounterListener = (value: number) => void
let counterListener: CounterListener | null = null
let counterCurrent = 0

function incrementCounterExternal() {
  counterCurrent += 1
  counterListener?.(counterCurrent)
}

function waitForPresentedFrame(cb: () => void) {
  requestAnimationFrame(() => {
    requestAnimationFrame(() => {
      cb()
    })
  })
}

function busyWait(ms: number) {
  if (ms <= 0) return
  const target = performance.now() + ms
  while (performance.now() < target) {
    // Intentional busy wait for harness fault check.
  }
}

function sleep(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms))
}

const CounterLabel = memo(function CounterLabel() {
  const [value, setValue] = useState(0)
  useEffect(() => {
    counterListener = setValue
    return () => {
      counterListener = null
    }
  }, [])
  return <div className="bench-counter">Counter: {value}</div>
})

const VirtualRowList = memo(function VirtualRowList({
  scrollRef,
}: {
  scrollRef: React.RefObject<HTMLDivElement | null>
}) {
  const virtualizer = useVirtualizer({
    count: ROWS.length,
    getScrollElement: () => scrollRef.current,
    estimateSize: () => ROW_HEIGHT,
    overscan: 5,
  })

  const virtualItems = virtualizer.getVirtualItems()

  return (
    <div ref={scrollRef} className="bench-list">
      <div
        className="bench-list-inner"
        style={{ height: `${virtualizer.getTotalSize()}px` }}
      >
        {virtualItems.map((vItem) => {
          const row = ROWS[vItem.index]!
          return (
            <div
              key={vItem.key}
              data-index={vItem.index}
              className="bench-row"
              style={{ transform: `translate3d(0, ${vItem.start}px, 0)` }}
            >
              <div
                className="bench-avatar"
                style={{ backgroundColor: PALETTE[row.colorIndex] }}
              />
              <div className="bench-text-stack">
                <div className="bench-row-title">{row.title}</div>
                <div className="bench-row-subtitle">{row.subtitle}</div>
              </div>
              <div className="bench-row-time">{row.time}</div>
              <div className="bench-row-sep" />
            </div>
          )
        })}
      </div>
    </div>
  )
})

const MountedOverlay = memo(function MountedOverlay() {
  return (
    <div className="bench-mount-overlay" data-testid="mount-overlay">
      {MOUNT_LABELS.map((label, i) => (
        <div key={i} className="bench-mount-row">
          {label}
        </div>
      ))}
    </div>
  )
})

export function App() {
  const scrollRef = useRef<HTMLDivElement | null>(null)
  const mountBtnRef = useRef<HTMLButtonElement | null>(null)
  const mountCallbackRef = useRef<((t0: number, nextMounted: boolean) => void) | null>(null)
  const mountedRef = useRef(false)

  const [mounted, setMounted] = useState(false)
  const [framework, setFramework] = useState<string>('web')

  const onMountClick = useCallback(() => {
    const t0 = performance.now()
    const next = !mountedRef.current
    mountedRef.current = next
    setMounted(next)
    mountCallbackRef.current?.(t0, next)
  }, [])

  useEffect(() => {
    let cancelled = false

    const runScroll = (cfg: BenchConfig): Promise<Record<string, unknown>> =>
      new Promise((resolve) => {
        const el = scrollRef.current
        if (!el) {
          resolve({ error: 'scroll element missing' })
          return
        }
        const durationS = cfg.scrollS
        const speed = cfg.scrollSpeed
        const maxScroll = Math.max(0, ROW_COUNT * ROW_HEIGHT - el.clientHeight)
        const targetDistance = Math.min(durationS * speed, maxScroll)

        let startMs = 0
        let prevMs = 0
        let frameCount = 0
        let finalOffset = 0
        let blankRowFrames = 0
        let totalBlankSlots = 0
        let prevExpectedStart = -1
        let prevExpectedEnd = -1
        const intervalsMs: number[] = []

        BRIDGE.emit({
          event: 'scroll_start',
          target_distance: targetDistance,
          burn_ms: cfg.burnMs,
        })

        const step = () => {
          if (cancelled) return
          const now = performance.now()

          // Inspect whether the DOM rendered all visible rows from the previous scroll step.
          if (prevExpectedStart >= 0 && prevExpectedEnd >= prevExpectedStart) {
            const rendered = new Set<number>()
            const nodes = el.querySelectorAll<HTMLElement>('.bench-row[data-index]')
            for (let i = 0; i < nodes.length; i++) {
              const raw = nodes[i]!.dataset.index
              if (raw !== undefined) rendered.add(Number(raw))
            }
            let blanks = 0
            for (let idx = prevExpectedStart; idx <= prevExpectedEnd; idx++) {
              if (!rendered.has(idx)) blanks += 1
            }
            if (blanks > 0) {
              blankRowFrames += 1
              totalBlankSlots += blanks
            }
          }

          if (startMs === 0) {
            startMs = now
            prevMs = now
          } else {
            intervalsMs.push(now - prevMs)
            prevMs = now
          }
          frameCount += 1

          const elapsedS = (now - startMs) / 1000
          const offset = Math.min(elapsedS * speed, targetDistance)
          finalOffset = offset
          el.scrollTop = offset

          prevExpectedStart = Math.max(0, Math.floor(offset / ROW_HEIGHT))
          prevExpectedEnd = Math.min(
            ROW_COUNT - 1,
            Math.floor((offset + Math.max(0, el.clientHeight - 1)) / ROW_HEIGHT),
          )

          if (cfg.burnMs > 0) {
            busyWait(cfg.burnMs)
          }

          if (elapsedS >= durationS) {
            const endMs = performance.now()
            const durMs = endMs - startMs
            BRIDGE.emit({
              event: 'scroll_end',
              frames: frameCount,
              final_offset: finalOffset,
              target_distance: targetDistance,
              blank_rows_supported: true,
              blank_row_frames: blankRowFrames,
              total_blank_slots: totalBlankSlots,
              duration_ms: durMs,
              occluded: document.hidden,
            })
            resolve({
              mode: cfg.mode,
              framework: cfg.framework,
              burn_ms: cfg.burnMs,
              scroll_intervals_ms: intervalsMs,
              frames: frameCount,
              final_offset: finalOffset,
              target_distance: targetDistance,
              duration_ms: durMs,
              blank_rows_supported: true,
              blank_row_frames: blankRowFrames,
              total_blank_slots: totalBlankSlots,
            })
            return
          }
          requestAnimationFrame(step)
        }

        requestAnimationFrame(step)
      })

    const runUpdate = (cfg: BenchConfig): Promise<void> =>
      new Promise((resolve) => {
        const durationS = cfg.updateS
        let startMs = 0
        let prevMs = 0
        let updates = 0
        const intervalsMs: number[] = []

        BRIDGE.emit({ event: 'update_start' })

        const step = () => {
          if (cancelled) return
          const now = performance.now()
          if (startMs === 0) {
            startMs = now
            prevMs = now
          } else {
            intervalsMs.push(now - prevMs)
            prevMs = now
          }
          incrementCounterExternal()
          updates += 1

          const elapsedS = (now - startMs) / 1000
          if (elapsedS >= durationS) {
            const durMs = performance.now() - startMs
            BRIDGE.emit({
              event: 'update_end',
              updates,
              duration_ms: durMs,
              occluded: document.hidden,
            })
            void BRIDGE.writeOutput({
              mode: 'update',
              framework: cfg.framework,
              updates,
              duration_ms: durMs,
              update_intervals_ms: intervalsMs,
            }).then(() => resolve())
            return
          }
          requestAnimationFrame(step)
        }

        requestAnimationFrame(step)
      })

    const runMount = async (cfg: BenchConfig): Promise<void> => {
      const btn = mountBtnRef.current
      if (!btn) return
      const reps = Math.max(1, cfg.mountReps)
      const pauseMs = cfg.mountPauseMs
      const mountMs: number[] = []
      const unmountMs: number[] = []

      const triggerAndMeasure = (): Promise<number> =>
        new Promise((resolve) => {
          mountCallbackRef.current = (t0) => {
            mountCallbackRef.current = null
            waitForPresentedFrame(() => {
              resolve(performance.now() - t0)
            })
          }
          btn.click()
        })

      for (let i = 0; i < reps; i++) {
        if (cancelled) return
        mountMs.push(await triggerAndMeasure())
        await sleep(pauseMs)
        unmountMs.push(await triggerAndMeasure())
        await sleep(pauseMs)
      }

      await BRIDGE.writeOutput({
        mode: 'mount',
        framework: cfg.framework,
        reps,
        mount_ms: mountMs,
        unmount_ms: unmountMs,
      })
      BRIDGE.emit({ event: 'mount_done', reps })
    }

    const start = async () => {
      const cfg = await BRIDGE.getConfig()
      if (cancelled) return
      setFramework(cfg.framework)
      document.title = `Desktop Bench (${cfg.framework})`

      waitForPresentedFrame(async () => {
        if (cancelled) return
        const visNodes = scrollRef.current?.querySelectorAll('.bench-row').length ?? 0
        BRIDGE.emit({
          event: 'first_frame',
          framework: cfg.framework,
          row_count: ROWS.length,
          visible_rows: visNodes,
          row0_title: ROWS[0]!.title,
        })

        if (cfg.mode === 'interactive') return

        if (cfg.mode === 'startup') {
          await sleep(cfg.holdMs)
          BRIDGE.emit({ event: 'done' })
          BRIDGE.quit()
          return
        }

        if (cfg.mode === 'screenshot') {
          await sleep(450)
          const size = await BRIDGE.captureScreenshot(cfg.screenshotPath)
          if (size) {
            BRIDGE.emit({
              event: 'screenshot_saved',
              path: cfg.screenshotPath,
              width: size.width,
              height: size.height,
            })
          }
          BRIDGE.emit({ event: 'done' })
          BRIDGE.quit()
          return
        }

        if (cfg.mode === 'scroll') {
          await sleep(500)
          const payload = await runScroll(cfg)
          await BRIDGE.writeOutput(payload)
          BRIDGE.emit({ event: 'done' })
          BRIDGE.quit()
          return
        }

        if (cfg.mode === 'lifecycle') {
          await sleep(cfg.warmupS * 1000)
          BRIDGE.emit({ event: 'mem_baseline_ready' })
          await sleep(300)
          BRIDGE.emit({ event: 'idle_start' })
          await sleep(cfg.idleS * 1000)
          BRIDGE.emit({ event: 'idle_end' })
          const payload = await runScroll(cfg)
          await BRIDGE.writeOutput(payload)
          await sleep(cfg.cooldownS * 1000)
          BRIDGE.emit({ event: 'mem_cooldown_ready' })
          await sleep(400)
          BRIDGE.emit({ event: 'done' })
          BRIDGE.quit()
          return
        }

        if (cfg.mode === 'update') {
          await sleep(500)
          await runUpdate(cfg)
          BRIDGE.emit({ event: 'done' })
          BRIDGE.quit()
          return
        }

        if (cfg.mode === 'mount') {
          await sleep(500)
          await runMount(cfg)
          BRIDGE.emit({ event: 'done' })
          BRIDGE.quit()
        }
      })
    }

    void start()
    return () => {
      cancelled = true
    }
  }, [])

  return (
    <div className="bench-root">
      <header className="bench-header">
        <span className="bench-title">100,000 Rows</span>
        <span className="bench-badge">{framework}</span>
        <div className="bench-spacer" />
        <CounterLabel />
        <button
          ref={mountBtnRef}
          type="button"
          className="bench-button"
          onClick={onMountClick}
        >
          {mounted ? 'Unmount 2,000' : 'Mount 2,000'}
        </button>
      </header>
      <VirtualRowList scrollRef={scrollRef} />
      {mounted ? <MountedOverlay /> : null}
    </div>
  )
}
