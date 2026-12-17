// The macOS bench app (apps/nitro-ui/src/App.tsx) on nitro-ui-windows (NitroUI 0.6.1). Two changes: NitroUI 0.6 makes
// list data sources with `new ListDataSource()`, and nitro-ui-desktop's `Button` is macOS-only, so the hidden tick
// button and the Mount/Unmount button are views with a TapGestureRecognizer, which the Windows harness
// (windows/native/BenchHarness.cpp) fires as a click or a UI Automation Invoke would.
import { memo, useCallback, useMemo, useState } from 'react'
import {
  Appearance,
  ListDataSource,
  List,
  ScrollView,
  ScrollViewContent,
  TapGestureRecognizer,
  Text,
  View,
  type ListRenderers,
} from 'nitro-ui-renderer'

const ROW_COUNT = 100_000
const MOUNT_COUNT = 2_000
const SEED = 0x5eedbeef
const GOLDEN = 0x9e3779b9

const PALETTE: readonly number[] = [
  0x2563ebff, 0x0891b2ff, 0x059669ff, 0x16a34aff,
  0xca8a04ff, 0xea580cff, 0xdc2626ff, 0xdb2777ff,
  0x9333eaff, 0x4f46e5ff, 0x0d9488ff, 0x475569ff,
]

const AVATAR_STYLES = PALETTE.map((background) => ({
  background,
  cornerRadius: 18,
}))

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

function hash32(input: number): number {
  let x = input >>> 0
  x = Math.imul(x ^ (x >>> 16), 0x85ebca6b) >>> 0
  x = Math.imul(x ^ (x >>> 13), 0xc2b2ae35) >>> 0
  return (x ^ (x >>> 16)) >>> 0
}

interface BenchRowData {
  readonly id: number
  readonly colorIndex: number
  readonly title: string
  readonly subtitle: string
  readonly time: string
}

type BenchListTypes = {
  row: BenchRowData
}

const DIGITS = Array.from({ length: 60 }, (_, n) => (n < 10 ? `0${n}` : `${n}`))

function buildDataSource() {
  const ds = new ListDataSource<BenchListTypes>()
  const items = new Array<{
    readonly key: string
    readonly type: 'row'
    readonly height: number
    readonly data: BenchRowData
  }>(ROW_COUNT)

  for (let i = 0; i < ROW_COUNT; i++) {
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
    items[i] = {
      key: `${i}`,
      type: 'row',
      height: 64,
      data: {
        id: i,
        colorIndex,
        title: `${first} ${last} — ${topic} #${i}`,
        subtitle: `${detail} in ${channel} · rev ${rev}`,
        time: `${DIGITS[hour]}:${DIGITS[minute]}`,
      },
    }
  }
  ds.replaceData(items, false)
  return ds
}

const MOUNT_LABELS = Array.from({ length: MOUNT_COUNT }, (_, i) => `Mounted row ${i}`)

Appearance.setColorScheme('light')
const DATA_SOURCE = buildDataSource()

const rootStyle = { background: 0xffffffff }
const rootLayout = { width: 1100, height: 700, flexDirection: 'column' as const }
const headerStyle = { background: 0xf4f5f7ff }
const headerLayout = {
  width: 1100,
  height: 56,
  flexDirection: 'row' as const,
  alignItems: 'center' as const,
  paddingHorizontal: 16,
}
const badgeLayout = { marginLeft: 8, marginTop: 1 }
const spacerLayout = { flex: 1 }
const counterLayout = { width: 140 }
const mountBtnWrapStyle = { background: 0xe5e7ebff, cornerRadius: 6 }
const mountBtnWrapLayout = {
  marginLeft: 12,
  width: 104,
  height: 30,
  justifyContent: 'center' as const,
  alignItems: 'center' as const,
}
const hiddenBtnLayout = {
  position: 'absolute' as const,
  left: -10,
  top: -10,
  width: 1,
  height: 1,
}
const hiddenBtnStyle = { opacity: 0 }
const headerSepStyle = { background: 0xe2e5eaff }
const headerSepLayout = {
  position: 'absolute' as const,
  left: 0,
  right: 0,
  bottom: 0,
  height: 1,
}
const listStyle = { background: 0xffffffff }
const listLayout = { width: 1100, height: 644 }

const rowStyle = { background: 0xffffffff }
const rowLayout = {
  width: 1100,
  height: 64,
  flexDirection: 'row' as const,
  alignItems: 'center' as const,
  paddingHorizontal: 16,
}
const avatarLayout = { width: 36, height: 36 }
const textStackLayout = {
  flex: 1,
  flexDirection: 'column' as const,
  justifyContent: 'center' as const,
  marginLeft: 12,
  marginRight: 12,
  gap: 2,
}
const timeLayout = { width: 46 }
const rowSepStyle = { background: 0xe5e7ebff }
const rowSepLayout = {
  position: 'absolute' as const,
  left: 64,
  right: 0,
  bottom: 0,
  height: 1,
}

const mountOverlayStyle = { background: 0xffffffff }
const mountOverlayLayout = {
  position: 'absolute' as const,
  left: 0,
  top: 56,
  width: 1100,
  height: 644,
}
const mountContentStyle = { background: 0xffffffff }
const mountContentLayout = {
  width: 1100,
  flexDirection: 'column' as const,
}
// One native text view per row, like the other apps (single-line labels centre vertically).
const mountItemLayout = {
  width: 1100,
  height: 28,
  paddingHorizontal: 16,
}

const LIST_RENDERERS: ListRenderers<BenchListTypes> = {
  row: ({ item }) => {
    const d = item.data
    return (
      <View style={rowStyle} layout={rowLayout}>
        <View style={AVATAR_STYLES[d.colorIndex]} layout={avatarLayout} />
        <View layout={textStackLayout}>
          <Text
            fontSize={14}
            fontWeight="bold"
            color={0x111827ff}
            numberOfLines={1}
            ellipsizeMode="tail"
          >
            {d.title}
          </Text>
          <Text
            fontSize={12}
            fontWeight="regular"
            color={0x6b7280ff}
            numberOfLines={1}
            ellipsizeMode="tail"
          >
            {d.subtitle}
          </Text>
        </View>
        <Text
          fontSize={12}
          fontWeight="regular"
          color={0x6b7280ff}
          textAlign="end"
          numberOfLines={1}
          layout={timeLayout}
        >
          {d.time}
        </Text>
        <View style={rowSepStyle} layout={rowSepLayout} />
      </View>
    )
  },
}

function useTap(onTap: () => void) {
  return useMemo(() => {
    const gesture = new TapGestureRecognizer()
    gesture.onTap = onTap
    return [gesture]
  }, [onTap])
}

const CounterSection = memo(function CounterSection() {
  const [counter, setCounter] = useState(0)
  const onTick = useCallback(() => {
    setCounter((c) => c + 1)
  }, [])
  const tickGestures = useTap(onTick)
  return (
    <>
      {/* bench-tick-btn: the harness finds it as the tappable view without text. */}
      <View gestureRecognizers={tickGestures} layout={hiddenBtnLayout} style={hiddenBtnStyle} />
      <Text
        fontSize={13}
        fontWeight="semibold"
        color={0x111827ff}
        textAlign="end"
        numberOfLines={1}
        layout={counterLayout}
      >
        {`Counter: ${counter}`}
      </Text>
    </>
  )
})

const MainList = memo(function MainList() {
  return (
    <List
      dataSource={DATA_SOURCE}
      renderers={LIST_RENDERERS}
      estimatedItemSize={64}
      showsVerticalScrollIndicator={true}
      showsHorizontalScrollIndicator={false}
      style={listStyle}
      layout={listLayout}
    />
  )
})

const MountedScroll = memo(function MountedScroll() {
  return (
    <ScrollView
      showsVerticalScrollIndicator={true}
      showsHorizontalScrollIndicator={false}
      style={mountOverlayStyle}
      layout={mountOverlayLayout}
    >
      <ScrollViewContent style={mountContentStyle} layout={mountContentLayout}>
        {MOUNT_LABELS.map((label, idx) => (
          <Text
            key={idx}
            layout={mountItemLayout}
            fontSize={13}
            fontWeight="regular"
            color={0x111827ff}
            numberOfLines={1}
          >
            {label}
          </Text>
        ))}
      </ScrollViewContent>
    </ScrollView>
  )
})

export function App() {
  const [mounted, setMounted] = useState(false)
  const toggleMount = useCallback(() => {
    setMounted((m) => !m)
  }, [])
  const mountGestures = useTap(toggleMount)

  return (
    <View style={rootStyle} layout={rootLayout}>
      <View style={headerStyle} layout={headerLayout}>
        <Text fontSize={16} fontWeight="bold" color={0x111827ff} numberOfLines={1}>
          100,000 Rows
        </Text>
        <Text
          fontSize={12}
          fontWeight="regular"
          color={0x6b7280ff}
          numberOfLines={1}
          layout={badgeLayout}
        >
          nitro-ui
        </Text>
        <View layout={spacerLayout} />
        <CounterSection />
        {/* bench-mount-btn: the harness finds it by its text. */}
        <View style={mountBtnWrapStyle} layout={mountBtnWrapLayout} gestureRecognizers={mountGestures}>
          <Text fontSize={12} fontWeight="medium" color={0x111827ff} numberOfLines={1}>
            {mounted ? 'Unmount 2,000' : 'Mount 2,000'}
          </Text>
        </View>
        <View style={headerSepStyle} layout={headerSepLayout} />
      </View>
      <MainList />
      {mounted ? <MountedScroll /> : null}
    </View>
  )
}
