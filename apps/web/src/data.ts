export const ROW_COUNT = 100_000
export const MOUNT_COUNT = 2_000
export const ROW_HEIGHT = 64

const SEED = 0x5eedbeef
const GOLDEN = 0x9e3779b9

export const PALETTE: readonly string[] = [
  '#2563EB', '#0891B2', '#059669', '#16A34A',
  '#CA8A04', '#EA580C', '#DC2626', '#DB2777',
  '#9333EA', '#4F46E5', '#0D9488', '#475569',
]

const FIRST = [
  'Aria', 'Ben', 'Clara', 'David', 'Elena', 'Felix', 'Grace', 'Henry',
  'Iris', 'Jack', 'Maya', 'Noah', 'Priya', 'Leo', 'Sofia', 'Omar',
]
const LAST = [
  'Patel', 'Kim', 'Rivera', 'Chen', 'Okafor', 'Novak', 'Silva', 'Brooks',
  'Sato', 'Meyer', 'Hassan', 'Lind', 'Costa', 'Walsh', 'Park', 'Diaz',
]
const TOPIC = [
  'Release Notes', 'Build Pipeline', 'Design Tokens', 'Memory Profile',
  'Scroll Physics', 'Layout Engine', 'Shader Cache', 'Window State',
  'Font Metrics', 'Frame Pacing', 'Asset Bundle', 'Thread Pool',
  'Event Loop', 'IPC Bridge', 'Text Shaping', 'Menu Actions',
]
const DETAIL = [
  'Updated draft', 'Merged branch', 'Reviewed diff', 'Added benchmark',
  'Fixed regression', 'Verified capture', 'Triaged issue', 'Closed milestone',
  'Pinned version', 'Exported trace', 'Tuned buffer', 'Cleaned cache',
  'Synced schema', 'Checked layout', 'Logged sample', 'Tagged build',
]
const CHANNEL = [
  '#desktop', '#rendering', '#perf', '#releases',
  '#design', '#infra', '#platform', '#core',
  '#qa', '#tooling', '#runtime', '#graphics',
  '#ui-kit', '#systems', '#triage', '#docs',
]

const DIGITS = Array.from({ length: 60 }, (_, n) => (n < 10 ? `0${n}` : `${n}`))

function hash32(input: number): number {
  let x = input >>> 0
  x = Math.imul(x ^ (x >>> 16), 0x85ebca6b) >>> 0
  x = Math.imul(x ^ (x >>> 13), 0xc2b2ae35) >>> 0
  return (x ^ (x >>> 16)) >>> 0
}

export interface BenchRow {
  readonly id: number
  readonly colorIndex: number
  readonly title: string
  readonly subtitle: string
  readonly time: string
}

export function generateRows(count: number = ROW_COUNT): BenchRow[] {
  const rows = new Array<BenchRow>(count)
  for (let i = 0; i < count; i++) {
    const h1 = hash32((SEED ^ Math.imul(i, GOLDEN)) >>> 0)
    const h2 = hash32((h1 + GOLDEN) >>> 0)
    const colorIndex = h1 % 12
    const first = FIRST[(h1 >>> 4) & 15]!
    const last = LAST[(h1 >>> 8) & 15]!
    const topic = TOPIC[(h1 >>> 12) & 15]!
    const detail = DETAIL[h2 & 15]!
    const channel = CHANNEL[(h2 >>> 4) & 15]!
    const hour = (h2 >>> 8) % 24
    const minute = (h2 >>> 16) % 60
    const rev = (h2 >>> 24) & 63
    rows[i] = {
      id: i,
      colorIndex,
      title: `${first} ${last} — ${topic} #${i}`,
      subtitle: `${detail} in ${channel} · rev ${rev}`,
      time: `${DIGITS[hour]}:${DIGITS[minute]}`,
    }
  }
  return rows
}

export const MOUNT_LABELS = Array.from({ length: MOUNT_COUNT }, (_, i) => `Mounted row ${i}`)
