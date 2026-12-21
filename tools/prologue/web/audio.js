// 程序化音频层：全部用 Web Audio API 实时合成，不加载任何音频文件。
// 用法见文件末尾的 createAudio() 注释。设计要点：
//  - 信号链：各声部 → 音乐总线 / 音效总线 → 主音量 → 压缩器 → 限幅器 → 输出，保证不削波。
//  - 背景音乐用种子化的模式生成器按小节生成，64 小节一循环；前瞻调度器（25 ms 一次，提前 0.15 s）排音符。
//  - 每个发声节点在结束时断开连接，并计数，stats() 可查看活跃声部数，防止长时间运行泄漏。
//  - 双人同屏（两个 iframe）时 secondary 只出音效、不出音乐，避免 BGM 叠两遍。

const PREFIX_DEFAULT = 'summer.audio.'
const LOOKAHEAD = 0.15 // 调度提前量（秒）
const TICK_MS = 25 // 调度器间隔
const FADE = 1.5 // 音乐交叉淡化时长
const MAX_SFX = 12 // 同时最多音效组数
const CYCLE_BARS = 64 // 音乐循环长度（小节）

// 12 个户外区域 → 音乐“地域族”。序号对应 regions.py 的 NAMES。
// 0 雾松林 1 北风山 2 月见洞 3 赤岩谷 4 常青林 5 风车草原 6 牧场 7 星落湖 8 岩岸 9 潮汐镇 10 白沙滩 11 沉船湾
export const REGION_FAMILY = ['forest', 'mountain', 'cave', 'cave', 'forest', 'meadow',
  'meadow', 'sea', 'sea', 'town', 'sea', 'sea']
export const FAMILIES = ['town', 'forest', 'sea', 'cave', 'mountain', 'meadow']
// 同一族里的变体：在族的风格上改几个参数（服务端的区域外观 look.music.variant 指定）。
//   autumn  枫树林：木琴琶音、刷子鼓、慢一点、暗一点，像落叶沙沙
//   bright  果园坡：更快、更亮，木琴分解和弦
//   station 枫桥镇：小镇风格，每个乐句开头敲一遍车站钟声动机
export const VARIANTS = {
  autumn: { bpm: 70, arp: 'marimba', perc: 'brush', bright: 3600, swing: 0.16 },
  bright: { bpm: 86, lead: 'pluck', arp: 'marimba', perc: 'soft', bright: 5800, swing: 0.08 },
  station: { chime: [12, 16, 19, 24] },
  // 第二章
  //   dusk   柿子巷：小镇的黄昏变体，长笛代手风琴拉长音，每隔一段远处响一声低低的汽笛
  //   rails  铁道旁荒地：山地的平缓变体，打击乐换成「咔嗒、咔嗒」的铁轨节奏
  dusk: { bpm: 72, lead: 'flute', arp: 'marimba', perc: 'brush', bright: 3800, swing: 0.14, whistle: [-5, -12] },
  rails: { bpm: 76, perc: 'rails', bright: 4400, swing: 0 },
  // 第三章：
  //   deep      常青深林：低音、慢、混响更大（密林）
  //   harp      古树之心：拨弦琶音当竖琴动机，留给传说
  //   ruins     风蚀石阵：town 的调式换成带降二级的古调，手鼓，像风吹过石缝
  //   sandglass 沙下回廊：cave 加更长的回声，乐句开头一串细碎的钟音像沙漏
  deep: { bpm: 64, root: 62, bright: 2800, send: 0.5, perc: 'brush', swing: 0.1 },
  harp: { bpm: 72, lead: 'flute', arp: 'pluck', bright: 4800, send: 0.45, swing: 0.06 },
  ruins: { bpm: 74, scale: [0, 1, 5, 7, 8], perc: 'hand', bright: 3800, send: 0.4, swing: 0 },
  sandglass: { bpm: 62, send: 0.65, chime: [24, 22, 19, 17] },
  // 第四章：
  //   harbor   雾港古城：town 换成带降二级的古调（同 ruins），每个乐句开头远处钟楼报时
  //   belfry   钟楼区：同一套古调，更慢、混响更大，钟声换成整点的四响
  //   fogwood  城外雾林：forest 的雾天变体，低一点、暗一点、刷子鼓
  //   fogDown  薄雾天整首降几个半音（场景里带 fog 时生效，见 normalize / makeSong）
  harbor: { bpm: 72, scale: [0, 1, 5, 7, 8], perc: 'hand', bright: 4000, send: 0.4, swing: 0.04, chime: [19, 24, 22, 15], fogDown: 3 },
  belfry: { bpm: 66, scale: [0, 1, 5, 7, 8], perc: 'hand', bright: 3400, send: 0.55, swing: 0, chime: [24, 19, 21, 14], fogDown: 2 },
  fogwood: { bpm: 64, root: 64, bright: 3000, send: 0.55, perc: 'brush', swing: 0.1, fogDown: 2 },
  // 第五章：
  //   thunder    雷鸣峡谷：山地变体，低音持续、手鼓更重、调式压暗，乐句开头远处一串低钟像闷雷
  //   gale       断崖风道：山地变体，更快、更亮，长笛当风声，几乎不摇摆
  //   industrial 废弃研究所外院：洞穴的极简变体，滴水打击乐留着，旋律换成干冷的拨弦、回声收短
  thunder: { bpm: 72, root: 60, scale: [0, 2, 3, 7, 10], perc: 'hand', bright: 3600, send: 0.5, swing: 0, chime: [-12, -7, -12] },
  gale: { bpm: 90, lead: 'flute', bright: 5600, send: 0.45, swing: 0.02 },
  industrial: { bpm: 66, lead: 'pluck', arp: 'pluck', bright: 2600, send: 0.3, swing: 0 },
  //   thunderstorm 雷鸣峡谷下雷雨时：thunder 加一层雷雨鼓（低沉大鼓 + 手鼓，乐句末一串通鼓像滚雷）
  //   bare         基地出事以后的研究所外院、主楼、档案室：洞穴的极简变体，只剩滴水和稀疏的低音拨弦
  thunderstorm: { bpm: 80, root: 60, scale: [0, 2, 3, 7, 10], perc: 'storm', bright: 3400, send: 0.5, swing: 0, chime: [-12, -7, -12] },
  bare: { bpm: 54, root: 52, lead: 'pluck', arp: 'pluck', perc: 'drip', bright: 1800, send: 0.2, swing: 0 },
}
// 第五章的剧情配乐：在区域本来的音乐上换变体（还是原来的家族）。
//   regionId 是 regions.py 的区域 / 房间 ID；ch5 是服务器下发的 trip.chapter5；sky 是当前天气。
//   基地出事以后（ch5.incident），研究所外院和两间屋子放 cave 的 bare；雷鸣峡谷下雷雨时放 mountain 的 thunderstorm。
//   其余情况原样返回 music（屋子里 music 是 undefined，照常放室内音乐）。
export const CH5_LAB = ['lab_yard', 'room.lab_main', 'room.lab_archive']
export function chapterMusic(music, regionId, ch5, sky) {
  if (ch5 && ch5.incident && CH5_LAB.includes(regionId)) return { family: 'cave', variant: 'bare' }
  if (regionId === 'thunder_gorge' && sky === '雷雨') return { family: 'mountain', variant: 'thunderstorm' }
  return music
}
export const MODES = ['title', 'field', 'indoor', 'battle', 'boss', 'result', 'fishing']
export const CUES = ['ui', 'confirm', 'back', 'menuOpen', 'menuClose', 'step', 'talk', 'throw', 'wobble',
  'caught', 'escaped', 'knockDown', 'getUp', 'card', 'signature', 'hit', 'victory', 'loss', 'levelUp',
  'evolve', 'evolveRise', 'evolveFanfare', 'coin', 'fishBite', 'fishNibble', 'fishSplash', 'reel', 'door', 'rustle', 'notice', 'error']

// 同一音效的最小间隔（毫秒），其余默认 30 ms
const RATE = { step: 120, ui: 40, talk: 55, wobble: 180, hit: 45, reel: 70, coin: 45, rustle: 90, notice: 150, error: 120 }
// 大音效：自动压低音乐（压低比例, 秒）
const AUTO_DUCK = { signature: [0.55, 1.4], victory: [0.7, 2.6], loss: [0.7, 2.6], evolve: [0.7, 3.2], evolveRise: [0.6, 3.6], evolveFanfare: [0.8, 3.0],
  caught: [0.5, 1.6], levelUp: [0.45, 1.2], knockDown: [0.35, 1.0] }
// 抢占优先级：数字越大越不容易被抢
const PRIORITY = { step: 0, ui: 0, talk: 0, rustle: 1, reel: 1, hit: 1, coin: 1, wobble: 2, card: 2,
  victory: 4, loss: 4, evolve: 4, evolveRise: 4, evolveFanfare: 4, caught: 4, signature: 3, levelUp: 3 }

// ---------- 小工具 ----------
function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}
function hash(...parts) {
  let h = 2166136261
  for (const ch of parts.join('|')) { h ^= ch.charCodeAt(0); h = Math.imul(h, 16777619) }
  return h >>> 0
}
const mtof = m => 440 * Math.pow(2, (m - 69) / 12)
const clamp = (v, a, b) => Math.min(b, Math.max(a, v))
const pick = (rng, arr) => arr[Math.floor(rng() * arr.length)]
const CHORD = { M: [0, 4, 7], m: [0, 3, 7], M7: [0, 4, 7, 11], m7: [0, 3, 7, 10], sus: [0, 5, 7], add9: [0, 4, 7, 14] }

// ---------- 曲风表 ----------
// root：调的主音 MIDI；scale：旋律音阶；prog：4 小节和弦进行若干套（[根音半音偏移, 和弦性质]）；
// lead/arp/bass/pad：音色；perc：打击乐风格；send：混响量；bright：主滤波截止频率
const STYLES = {
  town: { bpm: 84, root: 65, scale: [0, 2, 4, 7, 9], lead: 'pluck', arp: 'marimba', bass: 'softBass', pad: 'warm', perc: 'soft', send: 0.22, bright: 5200, swing: 0.08,
    prog: [[[0, 'M'], [9, 'm'], [5, 'M'], [7, 'M']], [[0, 'M'], [4, 'm'], [5, 'M'], [7, 'sus']], [[5, 'M7'], [7, 'M'], [4, 'm'], [9, 'm']], [[2, 'm7'], [7, 'M'], [0, 'add9'], [0, 'M']]] },
  forest: { bpm: 76, root: 67, scale: [0, 2, 4, 7, 9], lead: 'flute', arp: 'pluck', bass: 'softBass', pad: 'airy', perc: 'wood', send: 0.32, bright: 4200, swing: 0.12,
    prog: [[[0, 'M'], [10, 'M'], [5, 'M'], [0, 'M']], [[0, 'add9'], [5, 'M'], [10, 'M'], [5, 'M']], [[9, 'm'], [5, 'M'], [0, 'M'], [10, 'M']]] },
  sea: { bpm: 72, root: 63, scale: [0, 2, 4, 7, 9], lead: 'marimba', arp: 'bell', bass: 'softBass', pad: 'glass', perc: 'brush', send: 0.36, bright: 4800, swing: 0.16,
    prog: [[[0, 'M7'], [2, 'M'], [9, 'm7'], [7, 'M']], [[0, 'M7'], [2, 'M'], [0, 'M7'], [2, 'M']], [[5, 'M7'], [4, 'm7'], [2, 'm7'], [7, 'sus']]] },
  cave: { bpm: 70, root: 57, scale: [0, 3, 5, 7, 10], lead: 'bell', arp: 'bell', bass: 'softBass', pad: 'dark', perc: 'drip', send: 0.55, bright: 3000, swing: 0,
    prog: [[[0, 'm'], [8, 'M'], [3, 'M'], [10, 'M']], [[0, 'm7'], [5, 'm'], [8, 'M'], [7, 'm']], [[0, 'm'], [3, 'M'], [10, 'M'], [5, 'm7']]] },
  mountain: { bpm: 80, root: 62, scale: [0, 2, 5, 7, 9], lead: 'pluck', arp: 'pluck', bass: 'drone', pad: 'airy', perc: 'hand', send: 0.4, bright: 5000, swing: 0.05,
    prog: [[[0, 'sus'], [0, 'M'], [7, 'sus'], [5, 'M']], [[0, 'M'], [7, 'M'], [9, 'm'], [5, 'M']], [[5, 'add9'], [0, 'M'], [7, 'sus'], [0, 'M']]] },
  meadow: { bpm: 88, root: 60, scale: [0, 2, 4, 7, 9], lead: 'pluck', arp: 'marimba', bass: 'softBass', pad: 'warm', perc: 'soft', send: 0.2, bright: 6000, swing: 0.1,
    prog: [[[0, 'M'], [5, 'M'], [9, 'm'], [7, 'M']], [[0, 'add9'], [7, 'M'], [5, 'M'], [5, 'M']], [[9, 'm'], [5, 'M'], [0, 'M'], [7, 'M']]] },
  indoor: { bpm: 74, root: 65, scale: [0, 2, 4, 7, 9], lead: 'musicBox', arp: 'marimba', bass: 'softBass', pad: 'warm', perc: 'none', send: 0.25, bright: 4200, swing: 0.14,
    prog: [[[0, 'M7'], [9, 'm7'], [2, 'm7'], [7, 'M']], [[5, 'M7'], [4, 'm7'], [2, 'm7'], [7, 'sus']]] },
  title: { bpm: 72, root: 60, scale: [0, 2, 4, 7, 9], lead: 'bell', arp: 'pluck', bass: 'softBass', pad: 'warm', perc: 'none', send: 0.38, bright: 4600, swing: 0.06,
    prog: [[[0, 'M'], [7, 'M'], [9, 'm'], [5, 'M']], [[5, 'M7'], [0, 'M'], [2, 'm7'], [7, 'sus']]] },
  result: { bpm: 96, root: 67, scale: [0, 2, 4, 7, 9], lead: 'bell', arp: 'marimba', bass: 'softBass', pad: 'warm', perc: 'soft', send: 0.3, bright: 5600, swing: 0.06,
    prog: [[[0, 'M'], [5, 'M'], [7, 'M'], [0, 'M']], [[9, 'm'], [5, 'M'], [7, 'sus'], [7, 'M']]] },
  fishing: { bpm: 64, root: 63, scale: [0, 2, 4, 7, 9], lead: 'marimba', arp: 'bell', bass: 'softBass', pad: 'glass', perc: 'none', send: 0.4, bright: 3800, swing: 0.18,
    prog: [[[0, 'M7'], [0, 'M7'], [5, 'M7'], [5, 'M7']], [[9, 'm7'], [2, 'm7'], [5, 'M7'], [7, 'sus']]] },
  battle: { bpm: 128, root: 52, scale: [0, 3, 5, 7, 10], lead: 'square', arp: 'pluck', bass: 'pulseBass', pad: 'dark', perc: 'battle', send: 0.16, bright: 3200, swing: 0, fast: true,
    prog: [[[0, 'm'], [8, 'M'], [10, 'M'], [0, 'm']], [[0, 'm'], [5, 'm'], [10, 'M'], [7, 'M']], [[8, 'M'], [10, 'M'], [3, 'M'], [7, 'sus']]] },
  boss: { bpm: 140, root: 50, scale: [0, 1, 5, 7, 8], lead: 'square', arp: 'bell', bass: 'pulseBass', pad: 'dark', perc: 'boss', send: 0.2, bright: 2800, swing: 0, fast: true,
    prog: [[[0, 'm'], [1, 'M'], [0, 'm'], [8, 'M']], [[0, 'm'], [10, 'M'], [8, 'M'], [7, 'M']], [[5, 'm'], [1, 'M'], [7, 'M'], [7, 'M']]] },
}

// ---------- 存储（所有访问都包 try/catch） ----------
function load(prefix, key, fallback) {
  try {
    const raw = globalThis.localStorage?.getItem(prefix + key)
    if (raw == null) return fallback
    const v = JSON.parse(raw)
    return typeof v === typeof fallback ? v : fallback
  } catch { return fallback }
}
function save(prefix, key, value) {
  try { globalThis.localStorage?.setItem(prefix + key, JSON.stringify(value)) } catch { /* 无痕模式或配额满：忽略 */ }
}

/**
 * createAudio(opts)
 *  opts.role     'primary' | 'secondary'（默认 primary）。secondary 只出音效、不出音乐。
 *  opts.stereo   双人模式左右声像：primary 偏左、secondary 偏右。secondary 默认 true，primary 默认 false。
 *  opts.prefix   localStorage 前缀，默认 'summer.audio.'
 *  opts.meter    true 时挂一个分析器，stats() 返回当前峰值，便于调试电平。
 *  opts.now      可注入时钟（毫秒），用于限频；默认 performance.now。
 *  opts.maxSfx   同时最多音效组数，默认 12（同屏主机一份声音放两个座位的音效时给 24）。
 */
export function createAudio(opts = {}) {
  const role = opts.role === 'secondary' ? 'secondary' : 'primary'
  const stereo = opts.stereo ?? role === 'secondary'
  const prefix = opts.prefix || PREFIX_DEFAULT
  const now = opts.now || (() => (globalThis.performance ? performance.now() : Date.now()))
  const maxSfx = opts.maxSfx || MAX_SFX
  const doc = globalThis.document

  let enabled = load(prefix, 'enabled', true)
  const vol = {
    master: clamp(load(prefix, 'master', 0.7), 0, 1),
    music: clamp(load(prefix, 'music', 0.35), 0, 1),
    sfx: clamp(load(prefix, 'sfx', 1), 0, 1),
  }

  let ctx = null
  let nodes = null // 固定的总线节点
  let noise = null // 预渲染噪声 { white, pink }
  let timer = null
  let destroyed = false
  let hiddenSuspended = false
  const songs = [] // 正在播放 / 淡出中的歌曲
  let wantScene = null // 期望的场景（未解锁时先记住）
  let sceneKey = ''
  let rain = null // 雨声层
  let rainWant = 0 // 0 无 1 小雨 2 雷雨
  let rainIndoor = false
  const groups = [] // 活跃的音效组
  const lastPlayed = Object.create(null)
  const live = { music: 0, sfx: 0, ambient: 0 }
  let totalPlayed = 0, stolen = 0, limited = 0

  // ---------- 图构建 ----------
  function build() {
    const AC = globalThis.AudioContext || globalThis.webkitAudioContext
    if (!AC) return false
    ctx = new AC({ latencyHint: 'interactive' })
    const master = ctx.createGain()
    const comp = ctx.createDynamicsCompressor()
    comp.threshold.value = -16; comp.knee.value = 12; comp.ratio.value = 4
    comp.attack.value = 0.006; comp.release.value = 0.25
    const limiter = ctx.createDynamicsCompressor()
    limiter.threshold.value = -3; limiter.knee.value = 0; limiter.ratio.value = 20
    limiter.attack.value = 0.002; limiter.release.value = 0.1
    master.connect(comp).connect(limiter)
    let out = limiter
    let meter = null
    if (opts.meter) {
      meter = ctx.createAnalyser(); meter.fftSize = 2048
      limiter.connect(meter)
    }
    out.connect(ctx.destination)

    const music = ctx.createGain() // 音乐音量
    const duck = ctx.createGain() // 闪避
    music.connect(duck).connect(master)
    const sfx = ctx.createGain()
    let sfxOut = sfx
    if (stereo && ctx.createStereoPanner) {
      const pan = ctx.createStereoPanner()
      pan.pan.value = role === 'secondary' ? 0.65 : -0.65
      sfx.connect(pan); sfxOut = pan
    }
    sfxOut.connect(master)

    // 预渲染噪声，只做一次
    const len = ctx.sampleRate * 2
    const white = ctx.createBuffer(1, len, ctx.sampleRate)
    const pink = ctx.createBuffer(1, len, ctx.sampleRate)
    const w = white.getChannelData(0), p = pink.getChannelData(0)
    let b0 = 0, b1 = 0, b2 = 0
    const rng = mulberry32(12345)
    for (let i = 0; i < len; i++) {
      const r = rng() * 2 - 1
      w[i] = r
      b0 = 0.99765 * b0 + r * 0.099046
      b1 = 0.963 * b1 + r * 0.2965164
      b2 = 0.57 * b2 + r * 1.0526913
      p[i] = (b0 + b1 + b2 + r * 0.1848) * 0.2
    }
    noise = { white, pink }

    // 混响：生成一次衰减噪声冲激响应，所有声部共享一个卷积器
    const reverb = ctx.createConvolver()
    const irLen = Math.floor(ctx.sampleRate * 2.2)
    const ir = ctx.createBuffer(2, irLen, ctx.sampleRate)
    for (let c = 0; c < 2; c++) {
      const d = ir.getChannelData(c)
      for (let i = 0; i < irLen; i++) d[i] = (rng() * 2 - 1) * Math.pow(1 - i / irLen, 3.2)
    }
    reverb.buffer = ir
    const reverbOut = ctx.createGain(); reverbOut.gain.value = 0.5
    reverb.connect(reverbOut).connect(duck) // 混响主要服务音乐，跟随闪避
    const sfxSend = ctx.createGain(); sfxSend.gain.value = 0.12
    sfx.connect(sfxSend).connect(reverb)

    nodes = { master, comp, limiter, music, duck, sfx, reverb, meter }
    applyVolumes(true)
    return true
  }

  function applyVolumes(instant) {
    if (!nodes) return
    const t = ctx.currentTime
    const set = (param, v) => {
      param.cancelScheduledValues(t)
      if (instant) param.setValueAtTime(v, t)
      else { param.setValueAtTime(param.value, t); param.setTargetAtTime(v, t, 0.03) }
    }
    set(nodes.master.gain, enabled ? vol.master : 0)
    // 音乐内部有约 2.6 倍补偿，使默认 0.35 的音乐在游戏里不至于太轻
    set(nodes.music.gain, vol.music * 2.6)
    set(nodes.sfx.gain, vol.sfx)
  }

  // ---------- 声部（节点）管理 ----------
  // voice：一组同生共死的节点。所有 source 在同一时刻停止，结束时全部断开，计数减一。
  function voice(kind, srcs, all, stopAt, group) {
    live[kind]++
    let done = false
    const finish = () => {
      if (done) return
      done = true
      live[kind]--
      for (const n of all) { try { n.disconnect() } catch { /* 已断开 */ } }
      if (group) group.release(v)
    }
    const v = { srcs, finish }
    for (const s of srcs) { try { s.stop(stopAt) } catch { /* 忽略 */ } }
    srcs[0].onended = finish
    return v
  }

  function osc(type, f, t) {
    const o = ctx.createOscillator()
    o.type = type
    o.frequency.setValueAtTime(f, t)
    o.start(t)
    return o
  }
  function noiseSrc(buf, t) {
    const s = ctx.createBufferSource()
    s.buffer = noise[buf] || noise.white
    s.loop = true
    s.start(t, Math.random() * 1.5)
    return s
  }
  // 包络：起音 a，峰值 peak，指数衰减到 dur
  function env(g, t, a, peak, dur) {
    g.gain.setValueAtTime(0.0001, t)
    g.gain.linearRampToValueAtTime(peak, t + a)
    g.gain.exponentialRampToValueAtTime(0.0001, t + Math.max(a + 0.01, dur))
  }

  // ---------- 音效组 ----------
  function newGroup(cue, priority, gainValue, pan) {
    // 超出上限：抢最低优先级里最旧的
    while (groups.length >= maxSfx) {
      let victim = 0
      for (let i = 1; i < groups.length; i++) {
        if (groups[i].priority < groups[victim].priority) victim = i
      }
      groups[victim].kill()
      stolen++
    }
    const t0 = ctx.currentTime
    const out = ctx.createGain()
    out.gain.value = gainValue
    let tail = out
    let panner = null
    if (pan && ctx.createStereoPanner) {
      panner = ctx.createStereoPanner(); panner.pan.value = clamp(pan, -1, 1)
      out.connect(panner); tail = panner
    }
    tail.connect(nodes.sfx)
    const g = {
      cue, priority, out, voices: new Set(), dead: false,
      release(v) {
        g.voices.delete(v)
        if (!g.voices.size) g.close()
      },
      close() {
        if (g.closed) return
        g.closed = true
        try { out.disconnect() } catch { /* 忽略 */ }
        if (panner) { try { panner.disconnect() } catch { /* 忽略 */ } }
        const i = groups.indexOf(g)
        if (i >= 0) groups.splice(i, 1)
      },
      kill() {
        // 被抢占：快速淡出后停止所有源
        const t = ctx.currentTime
        out.gain.cancelScheduledValues(t)
        out.gain.setValueAtTime(out.gain.value, t)
        out.gain.linearRampToValueAtTime(0, t + 0.015)
        for (const v of g.voices) for (const s of v.srcs) { try { s.stop(t + 0.02) } catch { /* 忽略 */ } }
        const i = groups.indexOf(g)
        if (i >= 0) groups.splice(i, 1)
        if (!g.voices.size) g.close()
      },
    }
    groups.push(g)
    return { g, t0 }
  }

  // 音效里的单音：f→f2 滑音，可带滤波
  function tone(G, o) {
    const t = G.t0 + (o.t || 0) + (G.delay || 0)
    const dur = o.dur || 0.1
    const s = osc(o.type || 'sine', o.f * G.pitch, t)
    if (o.f2) s.frequency.exponentialRampToValueAtTime(Math.max(20, o.f2 * G.pitch), t + (o.glide || dur))
    if (o.detune) s.detune.value = o.detune
    const g = ctx.createGain()
    env(g, t, o.a ?? 0.004, o.vol ?? 0.2, dur)
    const all = [s, g]
    let head = s
    if (o.filter) {
      const f = ctx.createBiquadFilter()
      f.type = o.filter.type || 'lowpass'
      f.frequency.setValueAtTime(o.filter.f, t)
      if (o.filter.f2) f.frequency.exponentialRampToValueAtTime(o.filter.f2, t + dur)
      f.Q.value = o.filter.q ?? 0.7
      head.connect(f); head = f; all.push(f)
    }
    head.connect(g).connect(G.g.out)
    G.g.voices.add(voice('sfx', [s], all, t + dur + 0.05, G.g))
  }
  function hiss(G, o) {
    const t = G.t0 + (o.t || 0) + (G.delay || 0)
    const dur = o.dur || 0.1
    const s = noiseSrc(o.buf || 'white', t)
    const f = ctx.createBiquadFilter()
    f.type = o.type || 'bandpass'
    f.frequency.setValueAtTime(o.f || 2000, t)
    if (o.f2) f.frequency.exponentialRampToValueAtTime(o.f2, t + dur)
    f.Q.value = o.q ?? 1
    const g = ctx.createGain()
    env(g, t, o.a ?? 0.003, o.vol ?? 0.2, dur)
    s.connect(f).connect(g).connect(G.g.out)
    G.g.voices.add(voice('sfx', [s], [s, f, g], t + dur + 0.05, G.g))
  }
  const arp = (G, notes, step, o) => notes.forEach((m, i) => tone(G, { ...o, f: mtof(m), t: (o.t || 0) + i * step }))

  // 各音效的合成配方。G 提供 t0、pitch（倍率）、delay、opts。
  const RECIPES = {
    ui: G => tone(G, { type: 'triangle', f: 1320, dur: 0.035, vol: 0.07 }),
    confirm: G => { tone(G, { type: 'triangle', f: 880, dur: 0.07, vol: 0.12 }); tone(G, { type: 'triangle', f: 1320, t: 0.06, dur: 0.12, vol: 0.12 }) },
    back: G => { tone(G, { type: 'triangle', f: 880, dur: 0.06, vol: 0.1 }); tone(G, { type: 'triangle', f: 587, t: 0.055, dur: 0.1, vol: 0.1 }) },
    menuOpen: G => { arp(G, [76, 81, 88], 0.035, { type: 'sine', dur: 0.12, vol: 0.09 }); hiss(G, { f: 3000, f2: 6000, dur: 0.12, vol: 0.03, q: 0.8 }) },
    menuClose: G => { arp(G, [88, 81, 76], 0.035, { type: 'sine', dur: 0.1, vol: 0.08 }); hiss(G, { f: 5000, f2: 2500, dur: 0.1, vol: 0.025, q: 0.8 }) },
    step: G => {
      // 地面材质：grass 草 / sand 沙 / stone 石 / wood 木 / water 水
      const surf = G.opts.surface || 'grass'
      const j = 0.85 + Math.random() * 0.3
      if (surf === 'stone') { hiss(G, { type: 'bandpass', f: 1800 * j, dur: 0.04, vol: 0.06, q: 2 }); tone(G, { f: 180 * j, f2: 120, dur: 0.05, vol: 0.05 }) }
      else if (surf === 'wood') { tone(G, { type: 'triangle', f: 260 * j, f2: 180, dur: 0.06, vol: 0.08 }); hiss(G, { f: 1200, dur: 0.03, vol: 0.03 }) }
      else if (surf === 'sand') hiss(G, { type: 'lowpass', f: 1400 * j, dur: 0.07, vol: 0.07, buf: 'pink' })
      else if (surf === 'water') { hiss(G, { type: 'bandpass', f: 900 * j, f2: 2500, dur: 0.09, vol: 0.06, q: 1.5 }); tone(G, { f: 500 * j, f2: 900, dur: 0.05, vol: 0.03 }) }
      else hiss(G, { type: 'bandpass', f: 2600 * j, dur: 0.05, vol: 0.05, q: 1.2 })
    },
    talk: G => {
      // 对话字符音：opts.pitch 可传半音偏移区分角色
      const notes = [0, 2, 4, 7, 9]
      const m = 72 + notes[Math.floor(Math.random() * notes.length)]
      tone(G, { type: 'square', f: mtof(m), dur: 0.04, vol: 0.035, filter: { f: 2400 } })
    },
    throw: G => {
      hiss(G, { type: 'bandpass', f: 600, f2: 3500, dur: 0.32, vol: 0.14, q: 1.4, a: 0.05 })
      tone(G, { type: 'triangle', f: 300, f2: 900, dur: 0.28, vol: 0.06, a: 0.02 })
    },
    wobble: G => {
      // 球摇晃：opts.index（1–3）越往后音越高，增加悬念
      const k = 1 + (G.opts.index || 1) * 0.06
      tone(G, { type: 'triangle', f: 1500 * k, dur: 0.025, vol: 0.07 })
      tone(G, { type: 'sine', f: 330 * k, f2: 220 * k, dur: 0.16, vol: 0.12, t: 0.02 })
      tone(G, { type: 'triangle', f: 1300 * k, dur: 0.025, vol: 0.05, t: 0.16 })
    },
    caught: G => {
      tone(G, { type: 'triangle', f: 1800, dur: 0.03, vol: 0.1 })
      arp(G, [72, 76, 79, 84], 0.085, { type: 'triangle', dur: 0.3, vol: 0.12, t: 0.08 })
      arp(G, [91, 96, 100], 0.06, { type: 'sine', dur: 0.4, vol: 0.04, t: 0.42 })
    },
    escaped: G => {
      hiss(G, { type: 'highpass', f: 2500, dur: 0.08, vol: 0.12 })
      tone(G, { type: 'triangle', f: 700, f2: 260, dur: 0.3, vol: 0.12, t: 0.02 })
      tone(G, { type: 'sine', f: 520, f2: 200, dur: 0.25, vol: 0.06, t: 0.12 })
    },
    knockDown: G => {
      tone(G, { type: 'sine', f: 130, f2: 45, dur: 0.35, vol: 0.32 })
      hiss(G, { type: 'lowpass', f: 900, dur: 0.18, vol: 0.14, buf: 'pink' })
      arp(G, [79, 76, 72], 0.12, { type: 'sine', dur: 0.4, vol: 0.05, t: 0.25 })
    },
    getUp: G => {
      tone(G, { type: 'triangle', f: 400, f2: 1100, dur: 0.14, vol: 0.1 })
      for (let i = 0; i < 4; i++) hiss(G, { type: 'bandpass', f: 1800 + i * 200, dur: 0.04, vol: 0.05, t: 0.15 + i * 0.08 * (1 - i * 0.12) })
    },
    card: G => {
      hiss(G, { type: 'highpass', f: 2500, f2: 6000, dur: 0.09, vol: 0.08, a: 0.01 })
      tone(G, { type: 'triangle', f: 1046, dur: 0.06, vol: 0.06, t: 0.06 })
    },
    signature: G => {
      hiss(G, { type: 'bandpass', f: 400, f2: 4000, dur: 0.6, vol: 0.12, q: 2, a: 0.25 })
      tone(G, { type: 'sawtooth', f: 110, f2: 440, dur: 0.6, vol: 0.06, a: 0.2, filter: { f: 600, f2: 3000 } })
      arp(G, [72, 76, 79, 83, 86], 0.03, { type: 'triangle', dur: 0.8, vol: 0.06, t: 0.55 })
      tone(G, { type: 'sine', f: 70, f2: 40, dur: 0.5, vol: 0.25, t: 0.55 })
    },
    hit: G => {
      // opts.strength 0–1：力度
      const s = clamp(G.opts.strength ?? 0.6, 0, 1)
      hiss(G, { type: 'bandpass', f: 1200 + s * 1500, dur: 0.08 + s * 0.06, vol: 0.1 + s * 0.1, q: 0.9 })
      tone(G, { type: 'sine', f: 160, f2: 55, dur: 0.12 + s * 0.08, vol: 0.18 + s * 0.15 })
    },
    victory: G => {
      arp(G, [67, 72, 76], 0.11, { type: 'triangle', dur: 0.18, vol: 0.12 })
      tone(G, { type: 'triangle', f: mtof(79), dur: 0.9, vol: 0.13, t: 0.33 })
      arp(G, [60, 64, 67, 72], 0, { type: 'sine', dur: 1.3, vol: 0.05, t: 0.33, a: 0.05 })
      arp(G, [84, 88, 91], 0.07, { type: 'sine', dur: 0.6, vol: 0.035, t: 0.6 })
    },
    loss: G => {
      arp(G, [67, 63, 60, 55], 0.32, { type: 'triangle', dur: 0.6, vol: 0.09, a: 0.02 })
      arp(G, [48, 51, 55], 0, { type: 'sine', dur: 1.8, vol: 0.05, t: 0.9, a: 0.2 })
    },
    levelUp: G => {
      arp(G, [72, 76, 79, 84, 88], 0.06, { type: 'square', dur: 0.14, vol: 0.05, filter: { f: 3500 } })
      tone(G, { type: 'triangle', f: mtof(91), dur: 0.5, vol: 0.08, t: 0.3 })
    },
    evolve: G => {
      tone(G, { type: 'sawtooth', f: 220, f2: 880, dur: 1.8, glide: 1.6, vol: 0.05, a: 0.6, filter: { f: 500, f2: 4000 } })
      hiss(G, { type: 'bandpass', f: 800, f2: 6000, dur: 1.8, vol: 0.06, q: 3, a: 0.8 })
      arp(G, [72, 76, 79, 84, 88, 91, 96], 0.09, { type: 'triangle', dur: 0.7, vol: 0.06, t: 1.5 })
      arp(G, [60, 67, 72, 76], 0, { type: 'sine', dur: 1.6, vol: 0.05, t: 2.1, a: 0.05 })
    },
    // 进化仪式（ceremony.js）：变身时一路升高的光音，揭晓时一段明亮的号角。都是本作原创的合成音，不用外部素材。
    evolveRise: G => {
      tone(G, { type: 'sawtooth', f: 196, f2: 784, dur: 3.4, glide: 3.2, vol: 0.045, a: 0.9, filter: { f: 400, f2: 3600 } })
      tone(G, { type: 'triangle', f: 294, f2: 1175, dur: 3.4, glide: 3.2, vol: 0.035, a: 1.2 })
      hiss(G, { type: 'bandpass', f: 600, f2: 7000, dur: 3.4, vol: 0.05, q: 4, a: 2.4 })
      for (let i = 0; i < 10; i++) tone(G, { type: 'sine', f: mtof(84 + (i % 5) * 2), dur: 0.12, vol: 0.03, t: 0.6 + i * 0.27 * (1 - i * 0.05) })
    },
    evolveFanfare: G => {
      tone(G, { type: 'sine', f: 90, f2: 45, dur: 0.6, vol: 0.28 })
      hiss(G, { type: 'highpass', f: 3000, dur: 0.5, vol: 0.08 })
      arp(G, [65, 69, 72], 0.1, { type: 'square', dur: 0.16, vol: 0.045, filter: { f: 3200 }, t: 0.05 })
      arp(G, [70, 74, 77], 0.1, { type: 'square', dur: 0.16, vol: 0.045, filter: { f: 3200 }, t: 0.4 })
      tone(G, { type: 'triangle', f: mtof(81), dur: 1.4, vol: 0.12, t: 0.75 })
      arp(G, [53, 60, 65, 69, 72], 0, { type: 'sine', dur: 2.0, vol: 0.045, t: 0.75, a: 0.06 })
      arp(G, [89, 93, 96, 101], 0.08, { type: 'sine', dur: 0.7, vol: 0.03, t: 1.0 })
    },
    coin: G => { tone(G, { type: 'triangle', f: mtof(83), dur: 0.07, vol: 0.1 }); tone(G, { type: 'triangle', f: mtof(88), dur: 0.28, vol: 0.1, t: 0.07 }) },
    fishBite: G => {
      tone(G, { type: 'sine', f: 900, f2: 200, dur: 0.12, vol: 0.14 })
      hiss(G, { type: 'bandpass', f: 1200, f2: 600, dur: 0.25, vol: 0.12, q: 0.8 })
      tone(G, { type: 'triangle', f: 910, dur: 0.12, vol: 0.1, t: 0.2 })
      tone(G, { type: 'triangle', f: 1220, dur: 0.16, vol: 0.1, t: 0.33 })
    },
    // 假咬钩：浮漂轻轻一点，一声很轻的「嘀」。真咬钩（fishBite）要响得多。
    fishNibble: G => { tone(G, { type: 'sine', f: 620, f2: 520, dur: 0.07, vol: 0.06 }) },
    // 钓上岸：哗啦一声水花，再一个上扬的提示。
    fishSplash: G => {
      hiss(G, { type: 'bandpass', f: 900, f2: 2400, dur: 0.45, vol: 0.16, q: 0.6 })
      arp(G, [72, 76, 79, 84], 0.07, { type: 'triangle', dur: 0.16, vol: 0.08, t: 0.2 })
    },
    reel: G => { for (let i = 0; i < 5; i++) hiss(G, { type: 'bandpass', f: 3200, dur: 0.02, vol: 0.08, q: 4, t: i * 0.045 }) },
    door: G => {
      tone(G, { type: 'triangle', f: 150, f2: 110, dur: 0.12, vol: 0.18, filter: { f: 700 } })
      hiss(G, { type: 'lowpass', f: 600, dur: 0.1, vol: 0.08, buf: 'pink' })
      tone(G, { type: 'sawtooth', f: 320, f2: 420, dur: 0.35, vol: 0.025, t: 0.08, a: 0.08, filter: { type: 'bandpass', f: 900, q: 6 } })
    },
    rustle: G => {
      for (let i = 0; i < 4; i++) hiss(G, { type: 'bandpass', f: 2200 + Math.random() * 1800, dur: 0.09, vol: 0.06, q: 0.9, t: i * 0.07 + Math.random() * 0.02 })
    },
    notice: G => { tone(G, { type: 'triangle', f: 988, dur: 0.07, vol: 0.12 }); tone(G, { type: 'triangle', f: 1480, dur: 0.16, vol: 0.12, t: 0.08 }) },
    error: G => { tone(G, { type: 'square', f: 196, dur: 0.09, vol: 0.06, filter: { f: 900 } }); tone(G, { type: 'square', f: 185, dur: 0.14, vol: 0.06, t: 0.11, filter: { f: 900 } }) },
  }

  // ---------- 背景音乐 ----------
  function normalize(scene) {
    const s = scene || {}
    const mode = MODES.includes(s.mode) ? s.mode : 'field'
    let family = 'town', seedPart = 'x'
    if (typeof s.region === 'number' && Number.isFinite(s.region)) {
      family = REGION_FAMILY[s.region] || 'town'
      seedPart = String(s.region)
    } else if (FAMILIES.includes(s.region)) { family = s.region; seedPart = s.region }
    // 服务端下发的音乐属性优先（新区域不靠下标）。
    if (s.music && FAMILIES.includes(s.music.family)) family = s.music.family
    const variant = s.music && Object.hasOwn(VARIANTS, s.music.variant) ? s.music.variant : ''
    const ambient = mode === 'field' || mode === 'fishing' || mode === 'indoor'
    const night = ambient && !!s.night
    const rainLevel = ambient ? (s.rain === 'storm' ? 2 : s.rain ? 1 : 0) : 0
    const styleName = mode === 'field' ? family : mode
    const fieldVariant = mode === 'field' ? variant : ''
    // 第四章：薄雾天降调（只对写了 fogDown 的变体生效）。
    const fog = !!(fieldVariant && s.fog && VARIANTS[fieldVariant].fogDown)
    // 场景键不含雨：下雨只切雨声层，不重启旋律
    const key = [mode, styleName, seedPart, night ? 'n' : 'd', fieldVariant, fog ? 'f' : ''].join('|')
    return { mode, family, styleName, variant: fieldVariant, seedPart, night, rainLevel, key, indoor: mode === 'indoor', fog }
  }

  // 生成一首“歌”：动机、段落、和弦进行都由种子决定，64 小节后才重复
  function makeSong(sc) {
    const base = { ...(STYLES[sc.styleName] || STYLES.town), ...(VARIANTS[sc.variant] || {}) }
    const seed = hash(sc.styleName + (sc.variant || ''), sc.seedPart)
    const rng = mulberry32(seed)
    const night = sc.night
    const transpose = sc.mode === 'field' ? Math.floor(rng() * 3) - 1 : 0 // 同族区域略微换调
    const st = {
      ...base,
      root: base.root + transpose - (sc.fog ? base.fogDown || 0 : 0),
      bpm: Math.round(base.bpm * (night ? 0.85 : 1) * (0.97 + rng() * 0.06)),
      density: night ? 0.55 : 1,
      bright: night ? Math.min(1500, base.bright) : base.bright,
      send: night ? base.send + 0.15 : base.send,
      percVol: night ? 0.45 : 1,
    }
    // 动机：节奏 + 旋律轮廓
    const motifs = []
    for (let m = 0; m < 8; m++) {
      const notes = []
      const grid = st.fast ? 1 : 2 // 慢歌用八分音符网格
      let deg = Math.floor(rng() * 4)
      for (let s = 0; s < 16; s += grid) {
        const strong = s % 4 === 0
        const p = (strong ? 0.75 : 0.35) * (m % 4 === 3 ? 0.6 : 1)
        if (s === 0 || rng() < p) {
          const r = rng()
          deg += r < 0.15 ? -2 : r < 0.45 ? -1 : r < 0.6 ? 0 : r < 0.9 ? 1 : 2
          deg = clamp(deg, -3, 7)
          notes.push({ s, deg, len: grid * (rng() < 0.3 ? 2 : 1), strong })
        }
      }
      // 计算每个音的时值：延续到下一个音之前
      for (let i = 0; i < notes.length; i++) {
        const next = notes[i + 1] ? notes[i + 1].s : 16
        notes[i].len = Math.max(notes[i].len, Math.min(next - notes[i].s, 6))
      }
      motifs.push(notes)
    }
    // 4 段 × 16 小节；每段一种和弦进行和一种动机组合
    const forms = [['A', 'A', 'B', 'A'], ['A', 'B', 'A', 'C'], ['A', 'B', 'C', 'B']]
    const form = pick(rng, forms)
    const sections = form.map((letter, i) => ({
      letter,
      prog: st.prog[(letter.charCodeAt(0) - 65 + Math.floor(rng() * st.prog.length)) % st.prog.length],
      motifSet: letter === 'A' ? [0, 1, 0, 2] : letter === 'B' ? [3, 4, 3, 5] : [6, 7, 6, 2],
      arp: rng() < 0.6 || i === 2,
      lead: !(i === 0 && rng() < 0.5), // 有时第一段只有伴奏，像前奏
      density: [0.75, 1, 0.85, 1][i],
    }))
    return {
      sc, st, seed, motifs, sections,
      out: null, filter: null, send: null,
      step: 0, bar: 0, next: 0, events: null,
      fadeEnd: 0, stopAt: 0, done: false,
    }
  }

  function startSong(sc, fadeIn) {
    const song = makeSong(sc)
    const t = ctx.currentTime
    song.out = ctx.createGain()
    song.filter = ctx.createBiquadFilter()
    song.filter.type = 'lowpass'
    song.filter.frequency.value = song.st.bright
    song.filter.Q.value = 0.5
    song.send = ctx.createGain()
    song.send.gain.value = song.st.send
    song.filter.connect(song.out)
    song.out.connect(nodes.music)
    song.filter.connect(song.send).connect(nodes.reverb)
    song.out.gain.setValueAtTime(0.0001, t)
    song.out.gain.exponentialRampToValueAtTime(1, t + (fadeIn ? FADE : 0.05))
    song.next = t + 0.08
    songs.push(song)
    return song
  }

  function fadeOutSong(song) {
    if (song.stopAt) return
    const t = ctx.currentTime
    song.out.gain.cancelScheduledValues(t)
    song.out.gain.setValueAtTime(Math.max(0.0001, song.out.gain.value), t)
    song.out.gain.exponentialRampToValueAtTime(0.0001, t + FADE)
    song.send.gain.setTargetAtTime(0, t, FADE / 3)
    song.stopAt = t + FADE
  }

  function disposeSong(song) {
    song.done = true
    const i = songs.indexOf(song)
    if (i >= 0) songs.splice(i, 1)
    // 尾音（钢琴垫、混响）留 2.5 秒再断开
    const { out, filter, send } = song
    setTimeout(() => { for (const n of [out, filter, send]) { try { n.disconnect() } catch { /* 忽略 */ } } }, 2500)
  }

  // 把某小节展开成 16 个步进的事件
  function barEvents(song, barIndex) {
    const { st, sections, motifs } = song
    const cyc = barIndex % CYCLE_BARS
    const sec = sections[Math.floor(cyc / 16)]
    const inSec = cyc % 16
    const phraseBar = inSec % 4
    const rng = mulberry32(hash(song.seed, cyc))
    const [chordRoot, quality] = sec.prog[phraseBar]
    const chord = CHORD[quality].map(x => x + chordRoot)
    const pcs = new Set(chord.map(x => ((x % 12) + 12) % 12))
    const ev = Array.from({ length: 16 }, () => [])
    const density = st.density * sec.density
    const scale = st.scale, n = scale.length
    const degToMidi = (d, oct) => st.root + oct * 12 + scale[((d % n) + n) % n] + 12 * Math.floor(d / n)
    // 和弦根音在音阶中的大致位置
    let rootDeg = 0
    for (let d = 0; d < n; d++) if (Math.abs(scale[d] - (chordRoot % 12)) < Math.abs(scale[rootDeg] - (chordRoot % 12))) rootDeg = d
    const snap = m => { // 强拍贴近和弦音
      for (const off of [0, 1, -1, 2, -2]) if (pcs.has((((m + off) % 12) + 12) % 12)) return m + off
      return m
    }

    // 车站钟声：每个乐句第一小节的开头，四个音一拍一个
    if (st.chime && phraseBar === 0 && inSec % 8 === 0)
      st.chime.forEach((x, i) => ev[i * 4].push({ inst: 'bell', midi: st.root + x, len: 6, vel: 0.5 }))

    // 远处的汽笛：每个乐句第三小节的开头，两个拉长的低音
    if (st.whistle && phraseBar === 2 && inSec % 8 === 2)
      st.whistle.forEach((x, i) => ev[i * 8].push({ inst: 'flute', midi: st.root + x, len: 7, vel: 0.22 }))

    // 和声垫：每小节一个和弦
    ev[0].push({ inst: st.pad, notes: chord.map(x => st.root - 12 + x + (x > 9 ? -12 : 0)), len: 16, vel: 0.5 })

    // 低音
    if (st.bass === 'pulseBass') {
      for (let s = 0; s < 16; s += 2) ev[s].push({ inst: 'pulseBass', midi: st.root - 24 + chordRoot + (s === 6 || s === 14 ? 12 : 0), len: 1.6, vel: s % 4 === 0 ? 0.9 : 0.6 })
    } else if (st.bass === 'drone') {
      if (phraseBar === 0) ev[0].push({ inst: 'drone', midi: st.root - 24, len: 64, vel: 0.5 })
      ev[0].push({ inst: 'softBass', midi: st.root - 24 + chordRoot, len: 8, vel: 0.5 })
    } else {
      ev[0].push({ inst: 'softBass', midi: st.root - 24 + chordRoot, len: 7, vel: 0.7 })
      if (rng() < 0.7 * density) ev[8].push({ inst: 'softBass', midi: st.root - 24 + chordRoot + 7, len: 6, vel: 0.5 })
      if (rng() < 0.25 * density) ev[14].push({ inst: 'softBass', midi: st.root - 24 + chordRoot + 12, len: 2, vel: 0.35 })
    }

    // 主旋律：动机 + 变奏
    if (sec.lead && !(sc_isIntro(cyc) && song.sc.mode !== 'battle')) {
      const motif = motifs[sec.motifSet[phraseBar]]
      const base = rootDeg + (sec.letter === 'B' ? 2 : 0)
      const octave = st.lead === 'musicBox' || st.lead === 'bell' ? 1 : 0
      motif.forEach((note, i) => {
        if (!note.strong && rng() > density) return // 夜晚 / 安静段落稀疏一些
        if (rng() < 0.12) return // 小概率漏音，避免机械
        let deg = base + note.deg
        if (rng() < 0.18) deg += rng() < 0.5 ? 1 : -1 // 变奏
        let m = degToMidi(deg, octave)
        if (note.strong) m = snap(m)
        // 乐句最后一小节：最后一个音落在和弦根音上并延长
        const last = phraseBar === 3 && i === motif.length - 1
        if (last) m = snap(degToMidi(rootDeg, octave))
        ev[note.s].push({ inst: st.lead, midi: m, len: last ? 16 - note.s : note.len, vel: note.strong ? 0.85 : 0.65 })
      })
    }

    // 琶音 / 副旋律
    if (sec.arp && rng() < 0.85) {
      const tones = chord.map(x => st.root + x + (st.fast ? 0 : 12))
      tones.push(tones[0] + 12)
      const stepSize = st.fast ? 2 : (density < 0.8 ? 4 : 2)
      const up = rng() < 0.5
      let k = 0
      for (let s = 0; s < 16; s += stepSize) {
        if (!st.fast && rng() > 0.75 * density) { k++; continue }
        const idx = up ? k % tones.length : tones.length - 1 - (k % tones.length)
        ev[s].push({ inst: st.arp, midi: tones[idx], len: stepSize, vel: 0.35 })
        k++
      }
    }

    // 打击乐
    const pv = st.percVol
    const P = (s, inst, vel) => ev[s].push({ inst, vel: vel * pv })
    const fill = phraseBar === 3
    switch (st.perc) {
      case 'soft':
        P(0, 'kick', 0.55); if (rng() < 0.8) P(8, 'kick', 0.4)
        if (!song.sc.night) for (let s = 2; s < 16; s += 4) P(s, 'shaker', s % 8 === 2 ? 0.35 : 0.25)
        if (rng() < 0.5) P(12, 'rim', 0.3)
        break
      case 'wood':
        P(0, 'handDrum', 0.5)
        for (const s of [3, 6, 10, 13]) if (rng() < 0.6 * density) P(s, 'wood', 0.3)
        break
      case 'brush':
        P(0, 'kick', 0.4); P(4, 'brush', 0.35); P(12, 'brush', 0.35)
        if (rng() < 0.5) P(10, 'brush', 0.2)
        break
      case 'rails':
        // 车轮压过铁轨接缝：两短一停
        for (const s of [0, 3, 8, 11]) P(s, s % 8 === 0 ? 'rim' : 'wood', s % 8 === 0 ? 0.32 : 0.22)
        if (rng() < 0.4 * density) P(14, 'brush', 0.18)
        break
      case 'storm':
        // 雷雨鼓：低沉的大鼓加手鼓，乐句最后一小节一串通鼓像滚雷
        P(0, 'kick', 0.7); P(6, 'handDrum', 0.4); P(8, 'kick', 0.55); P(14, 'handDrum', 0.35)
        if (rng() < 0.6 * density) P(11, 'handDrum', 0.3)
        if (fill) for (const s of [12, 13, 14, 15]) P(s, 'tom', 0.35 + (s - 12) * 0.08)
        break
      case 'drip':
        if (rng() < 0.6) P(Math.floor(rng() * 16), 'drip', 0.4)
        if (rng() < 0.3) P(Math.floor(rng() * 16), 'drip', 0.3)
        break
      case 'hand':
        for (const s of [0, 6, 8, 14]) if (s === 0 || rng() < 0.7 * density) P(s, 'handDrum', s === 0 ? 0.55 : 0.35)
        if (!song.sc.night) for (let s = 4; s < 16; s += 8) P(s, 'shaker', 0.25)
        break
      case 'battle':
        P(0, 'kick', 0.9); P(8, 'kick', 0.8); if (rng() < 0.5) P(10, 'kick', 0.5)
        P(4, 'snare', 0.6); P(12, 'snare', 0.65)
        for (let s = 0; s < 16; s += 2) P(s, 'hat', s % 4 === 2 ? 0.35 : 0.22)
        if (fill) for (const s of [13, 14, 15]) P(s, 'snare', 0.35 + (s - 13) * 0.1)
        break
      case 'boss':
        for (const s of [0, 3, 8, 11]) P(s, 'kick', 0.85)
        P(12, 'snare', 0.65); if (rng() < 0.5) P(4, 'snare', 0.4)
        for (let s = 0; s < 16; s += 2) P(s, 'hat', 0.2)
        if (fill) for (const s of [12, 13, 14, 15]) P(s, 'tom', 0.5)
        break
      default: break
    }
    return ev
  }
  function sc_isIntro(cyc) { return cyc < 2 } // 每次循环开头两小节不放主旋律，起前奏作用

  // 音乐乐器：所有节点挂在 song.filter 上
  function playInst(song, e, t, stepDur) {
    const dest = song.filter
    const dur = (e.len || 1) * stepDur
    const v = e.vel ?? 0.5
    const mk = (type, f) => osc(type, f, t)
    const gainEnv = (g, a, peak, rel) => env(g, t, a, peak, rel)
    const done = (srcs, all, end) => voice('music', srcs, all, end)
    switch (e.inst) {
      case 'pluck': {
        const o = mk('triangle', mtof(e.midi)), o2 = mk('sine', mtof(e.midi) * 2)
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'
        f.frequency.setValueAtTime(3200, t); f.frequency.exponentialRampToValueAtTime(700, t + 0.4)
        const g = ctx.createGain(), g2 = ctx.createGain(); g2.gain.value = 0.25
        const end = Math.min(1.4, dur + 0.5)
        gainEnv(g, 0.005, 0.12 * v, end)
        o.connect(f); o2.connect(g2).connect(f); f.connect(g).connect(dest)
        done([o, o2], [o, o2, f, g, g2], t + end + 0.05)
        break
      }
      case 'flute': {
        const o = mk('sine', mtof(e.midi))
        const lfo = mk('sine', 5.2), lg = ctx.createGain(); lg.gain.value = mtof(e.midi) * 0.006
        lfo.connect(lg).connect(o.frequency)
        const g = ctx.createGain()
        const end = dur + 0.25
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.1 * v, t + 0.07)
        g.gain.setValueAtTime(0.1 * v, t + Math.max(0.08, dur - 0.05))
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(g).connect(dest)
        done([o, lfo], [o, lfo, lg, g], t + end + 0.05)
        break
      }
      case 'marimba': {
        const f0 = mtof(e.midi)
        const o = mk('sine', f0), o2 = mk('sine', f0 * 4)
        const g = ctx.createGain(), g2 = ctx.createGain()
        gainEnv(g, 0.003, 0.14 * v, 0.7); gainEnv(g2, 0.002, 0.03 * v, 0.12)
        o.connect(g).connect(dest); o2.connect(g2).connect(dest)
        done([o, o2], [o, o2, g, g2], t + 0.75)
        break
      }
      case 'bell':
      case 'musicBox': {
        const f0 = mtof(e.midi) * (e.inst === 'musicBox' ? 2 : 1)
        const o = mk('sine', f0), o2 = mk('sine', f0 * 2.76)
        const g = ctx.createGain(), g2 = ctx.createGain()
        const end = e.inst === 'musicBox' ? 1.1 : 1.6
        gainEnv(g, 0.003, 0.09 * v, end); gainEnv(g2, 0.002, 0.025 * v, end * 0.3)
        o.connect(g).connect(dest); o2.connect(g2).connect(dest)
        done([o, o2], [o, o2, g, g2], t + end + 0.05)
        break
      }
      case 'square': {
        // 战斗主旋律：方波过低通，避免刺耳
        const o = mk('square', mtof(e.midi)), o2 = mk('square', mtof(e.midi))
        o2.detune.value = 8
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 1
        f.frequency.setValueAtTime(2600, t); f.frequency.exponentialRampToValueAtTime(1200, t + dur)
        const g = ctx.createGain()
        const end = dur + 0.08
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.05 * v, t + 0.01)
        g.gain.setTargetAtTime(0.032 * v, t + 0.02, 0.08)
        g.gain.setValueAtTime(0.032 * v, t + Math.max(0.03, dur - 0.02))
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(f); o2.connect(f); f.connect(g).connect(dest)
        done([o, o2], [o, o2, f, g], t + end + 0.05)
        break
      }
      case 'warm':
      case 'airy':
      case 'glass':
      case 'dark': {
        // 和声垫：每个和弦音两只略失谐的振荡器，共用一个滤波器和包络
        const type = e.inst === 'glass' ? 'triangle' : e.inst === 'airy' ? 'sine' : 'sawtooth'
        const cutoff = e.inst === 'dark' ? 700 : e.inst === 'warm' ? 1100 : 2400
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = Math.min(cutoff, song.st.bright); f.Q.value = 0.3
        const g = ctx.createGain()
        const peak = (type === 'sawtooth' ? 0.022 : 0.04) * v
        const end = dur + 0.9
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(peak, t + Math.min(0.8, dur * 0.4))
        g.gain.setValueAtTime(peak, t + dur * 0.85)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        const srcs = []
        for (const m of e.notes) for (const d of [-7, 7]) {
          const o = mk(type, mtof(m)); o.detune.value = d; o.connect(f); srcs.push(o)
        }
        f.connect(g).connect(dest)
        done(srcs, [...srcs, f, g], t + end + 0.05)
        break
      }
      case 'softBass': {
        const o = mk('triangle', mtof(e.midi))
        const g = ctx.createGain()
        const end = Math.min(dur, 2) + 0.15
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.16 * v, t + 0.02)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(g).connect(dest)
        done([o], [o, g], t + end + 0.05)
        break
      }
      case 'drone': {
        const o = mk('sine', mtof(e.midi)), o2 = mk('sine', mtof(e.midi + 7))
        const g = ctx.createGain()
        const end = dur
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.05 * v, t + 2)
        g.gain.setValueAtTime(0.05 * v, t + end - 2)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(g); o2.connect(g); g.connect(dest)
        done([o, o2], [o, o2, g], t + end + 0.05)
        break
      }
      case 'pulseBass': {
        const o = mk('sawtooth', mtof(e.midi))
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 2
        f.frequency.setValueAtTime(900, t); f.frequency.exponentialRampToValueAtTime(220, t + dur)
        const g = ctx.createGain()
        gainEnv(g, 0.005, 0.12 * v, dur + 0.05)
        o.connect(f).connect(g).connect(dest)
        done([o], [o, f, g], t + dur + 0.1)
        break
      }
      default: playDrum(song, e, t)
    }
  }

  function playDrum(song, e, t) {
    const dest = song.filter
    const v = e.vel ?? 0.5
    const drumNoise = (type, f, q, d, peak, buf) => {
      const s = noiseSrc(buf || 'white', t)
      const fl = ctx.createBiquadFilter(); fl.type = type; fl.frequency.value = f; fl.Q.value = q
      const g = ctx.createGain(); env(g, t, 0.002, peak, d)
      s.connect(fl).connect(g).connect(dest)
      voice('music', [s], [s, fl, g], t + d + 0.03)
    }
    const drumTone = (type, f, f2, d, peak) => {
      const o = osc(type, f, t)
      o.frequency.exponentialRampToValueAtTime(f2, t + d)
      const g = ctx.createGain(); env(g, t, 0.002, peak, d)
      o.connect(g).connect(dest)
      voice('music', [o], [o, g], t + d + 0.03)
    }
    switch (e.inst) {
      case 'kick': drumTone('sine', 120, 42, 0.22, 0.3 * v); break
      case 'snare': drumNoise('bandpass', 1900, 0.8, 0.14, 0.16 * v); drumTone('triangle', 200, 150, 0.08, 0.08 * v); break
      case 'hat': drumNoise('highpass', 7500, 0.7, 0.04, 0.06 * v); break
      case 'shaker': drumNoise('bandpass', 6000, 1.2, 0.06, 0.07 * v); break
      case 'rim': drumTone('triangle', 900, 700, 0.04, 0.08 * v); break
      case 'wood': drumTone('sine', 780 + Math.random() * 120, 600, 0.06, 0.12 * v); break
      case 'brush': drumNoise('bandpass', 3500, 0.6, 0.18, 0.06 * v, 'pink'); break
      case 'handDrum': drumTone('sine', 210, 120, 0.2, 0.22 * v); drumNoise('lowpass', 700, 0.7, 0.05, 0.05 * v, 'pink'); break
      case 'tom': drumTone('sine', 160, 80, 0.2, 0.25 * v); break
      case 'drip': drumTone('sine', 1000 + Math.random() * 800, 2400, 0.08, 0.08 * v); break
      default: break
    }
  }

  // ---------- 雨声层 ----------
  function setRain(level, indoor) {
    if (!ctx || role === 'secondary') return
    const t = ctx.currentTime
    if (rain && (rain.level !== level || rain.indoor !== indoor)) {
      const r = rain; rain = null
      r.g.gain.cancelScheduledValues(t)
      r.g.gain.setValueAtTime(r.g.gain.value, t)
      r.g.gain.linearRampToValueAtTime(0, t + FADE)
      try { r.src.stop(t + FADE + 0.05) } catch { /* 忽略 */ }
    }
    if (!level || rain) return
    const src = ctx.createBufferSource()
    src.buffer = noise.pink; src.loop = true
    const hp = ctx.createBiquadFilter(); hp.type = 'highpass'; hp.frequency.value = indoor ? 200 : 500
    const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = indoor ? 900 : level === 2 ? 5000 : 3600
    const g = ctx.createGain()
    const target = (level === 2 ? 0.2 : 0.12) * (indoor ? 0.6 : 1)
    g.gain.setValueAtTime(0, t)
    g.gain.linearRampToValueAtTime(target, t + FADE)
    src.connect(hp).connect(lp).connect(g).connect(nodes.music)
    src.start(t)
    rain = { src, g, level, indoor, nextDrop: t + 0.5, nextThunder: t + 8 + Math.random() * 10 }
    live.ambient++
    src.onended = () => { live.ambient--; for (const n of [src, hp, lp, g]) { try { n.disconnect() } catch { /* 忽略 */ } } }
  }

  // 雨滴和雷声由调度器偶尔触发
  function rainTick(t) {
    if (!rain) return
    const horizon = t + LOOKAHEAD
    while (rain.nextDrop < horizon) {
      const at = rain.nextDrop
      const g = ctx.createGain()
      const o = osc('sine', 1800 + Math.random() * 2200, at)
      o.frequency.exponentialRampToValueAtTime(3500 + Math.random() * 1500, at + 0.03)
      env(g, at, 0.001, (rain.indoor ? 0.008 : 0.018) * Math.random(), 0.04)
      o.connect(g).connect(nodes.music)
      voice('ambient', [o], [o, g], at + 0.06)
      rain.nextDrop = at + 0.05 + Math.random() * (rain.level === 2 ? 0.15 : 0.35)
    }
    if (rain.level === 2 && rain.nextThunder < horizon) {
      const at = rain.nextThunder
      const s = noiseSrc('pink', at)
      const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'
      lp.frequency.setValueAtTime(400, at); lp.frequency.exponentialRampToValueAtTime(80, at + 3)
      const g = ctx.createGain()
      g.gain.setValueAtTime(0.0001, at)
      g.gain.linearRampToValueAtTime(0.35 * (rain.indoor ? 0.5 : 1), at + 0.15)
      g.gain.exponentialRampToValueAtTime(0.0001, at + 3.2)
      s.connect(lp).connect(g).connect(nodes.music)
      voice('ambient', [s], [s, lp, g], at + 3.3)
      rain.nextThunder = at + 14 + Math.random() * 20
    }
  }

  // ---------- 前瞻调度器 ----------
  function tick() {
    if (!ctx || ctx.state !== 'running' || !enabled) return
    const t = ctx.currentTime
    const horizon = t + LOOKAHEAD
    for (const song of songs.slice()) {
      if (song.stopAt && t > song.stopAt) { disposeSong(song); continue }
      // 后台节流或挂起后回来：跳过积压，不一次性补排
      if (song.next < t - 0.1) song.next = t + 0.02
      const stepDur = 60 / song.st.bpm / 4
      while (song.next < horizon) {
        const s = song.step % 16
        if (s === 0) song.events = barEvents(song, song.bar)
        const swing = s % 2 === 1 ? song.st.swing * stepDur : 0
        if (!song.stopAt || song.next < song.stopAt) {
          for (const e of song.events[s]) playInst(song, e, song.next + swing, stepDur)
        }
        song.next += stepDur
        song.step++
        if (song.step % 16 === 0) song.bar++
      }
    }
    rainTick(t)
  }

  function startTimer() {
    if (!timer && !destroyed) timer = setInterval(tick, TICK_MS)
  }
  function stopTimer() {
    if (timer) { clearInterval(timer); timer = null }
  }

  // 应用期望的场景（解锁后 / 开启后调用）
  function applyScene(fadeIn) {
    if (!ctx || !enabled || role === 'secondary' || !wantScene) return
    const sc = normalize(wantScene)
    if (sc.key !== sceneKey || !songs.some(s => !s.stopAt)) {
      for (const s of songs) fadeOutSong(s)
      startSong(sc, fadeIn)
      sceneKey = sc.key
    }
    rainWant = sc.rainLevel; rainIndoor = sc.indoor
    setRain(rainWant, rainIndoor)
  }

  // ---------- 可见性：切后台挂起 ----------
  function onVisibility() {
    if (!ctx) return
    if (doc.hidden) { hiddenSuspended = true; ctx.suspend().catch(() => {}) }
    else if (hiddenSuspended) { hiddenSuspended = false; if (enabled) ctx.resume().catch(() => {}) }
  }
  if (doc) doc.addEventListener('visibilitychange', onVisibility)

  // ---------- 公共 API ----------
  const api = {
    role,
    // 首次用户手势时调用：创建或恢复 AudioContext
    unlock() {
      if (destroyed) return Promise.resolve(false)
      try {
        if (!ctx && !build()) return Promise.resolve(false)
      } catch { return Promise.resolve(false) }
      startTimer()
      const p = enabled ? ctx.resume() : Promise.resolve()
      return p.then(() => { applyScene(true); return true }, () => false)
    },

    setEnabled(on) {
      enabled = !!on
      save(prefix, 'enabled', enabled)
      if (!ctx) return
      applyVolumes(true) // 静音立即生效
      if (enabled) {
        ctx.resume().catch(() => {})
        applyScene(true)
      } else {
        // 停掉音乐与雨声，释放 CPU；重新开启时从头淡入
        for (const s of songs.slice()) { fadeOutSong(s); disposeSong(s) }
        sceneKey = ''
        setRain(0, false)
        for (const g of groups.slice()) g.kill()
      }
    },
    isEnabled: () => enabled,

    setVolumes(v = {}) {
      for (const k of ['master', 'music', 'sfx']) {
        if (typeof v[k] === 'number' && Number.isFinite(v[k])) { vol[k] = clamp(v[k], 0, 1); save(prefix, k, vol[k]) }
      }
      applyVolumes(false)
    },
    getVolumes: () => ({ ...vol }),

    // 播放命名音效。opts: { volume 0–1, pitch 半音, pan -1..1, delay 秒, surface, strength, index, channel }
    // channel：限流分开记（同屏主机按座位分，两人同时走路的脚步声各响各的，同以前两份声音一样）。
    play(cue, o = {}) {
      if (!enabled || !ctx || ctx.state === 'closed' || destroyed) return false
      const recipe = RECIPES[cue]
      if (!recipe) return false
      // 按实际发声时刻限流：同一刻排好的三次晃动（delay 不同）都要能响。
      const tNow = now() + Math.max(0, o.delay || 0) * 1000
      const gap = RATE[cue] ?? 30
      const key = (o.channel || '') + cue
      if (lastPlayed[key] != null && Math.abs(tNow - lastPlayed[key]) < gap) { limited++; return false }
      lastPlayed[key] = tNow
      if (ctx.state === 'suspended' && !hiddenSuspended) ctx.resume().catch(() => {})
      try {
        const { g, t0 } = newGroup(cue, PRIORITY[cue] ?? 2, clamp(o.volume ?? 1, 0, 2), o.pan)
        const G = { g, t0, delay: Math.max(0, o.delay || 0), pitch: Math.pow(2, (o.pitch || 0) / 12), opts: o }
        recipe(G)
        if (!g.voices.size) g.close()
        totalPlayed++
        const d = AUTO_DUCK[cue]
        if (d && o.duck !== false) api.duck(d[0], d[1])
        return true
      } catch (err) {
        if (opts.debug) console.warn('[audio] cue failed', cue, err)
        return false
      }
    },

    // 切换背景音乐场景；场景不变则什么都不做
    music(scene, immediate = false) {
      wantScene = scene ? { ...scene } : null
      if (role === 'secondary' || !ctx || !enabled) return
      if (!scene) {
        for (const song of songs.slice()) {
          if (immediate) {
            song.out.gain.cancelScheduledValues(ctx.currentTime)
            song.out.gain.value = 0
            song.send.gain.value = 0
            disposeSong(song)
          } else fadeOutSong(song)
        }
        sceneKey = ''
        setRain(0, false)
        return
      }
      applyScene(true)
    },

    // 压低音乐 amount（0–1）持续 seconds 秒，之后平滑恢复
    duck(amount = 0.5, seconds = 1) {
      if (!nodes) return
      const t = ctx.currentTime
      const p = nodes.duck.gain
      const target = clamp(1 - amount, 0, 1)
      const until = t + Math.max(0.05, seconds)
      if (api._duckUntil > t && api._duckTarget <= target && api._duckUntil >= until) return
      const lvl = Math.min(target, api._duckUntil > t ? api._duckTarget : 1)
      const end = Math.max(until, api._duckUntil > t ? api._duckUntil : 0)
      p.cancelScheduledValues(t)
      p.setValueAtTime(p.value, t)
      p.setTargetAtTime(lvl, t, 0.04)
      p.setTargetAtTime(1, end, 0.35)
      api._duckUntil = end; api._duckTarget = lvl
    },
    _duckUntil: 0,
    _duckTarget: 1,

    suspend() { if (ctx) return ctx.suspend().catch(() => {}); return Promise.resolve() },
    resume() { if (ctx && enabled) return ctx.resume().catch(() => {}); return Promise.resolve() },

    stats() {
      let level
      if (nodes?.meter) {
        const buf = new Float32Array(nodes.meter.fftSize)
        nodes.meter.getFloatTimeDomainData(buf)
        let pk = 0, sum = 0
        for (const x of buf) { pk = Math.max(pk, Math.abs(x)); sum += x * x }
        level = { peak: pk, rms: Math.sqrt(sum / buf.length) }
      }
      return {
        state: ctx ? ctx.state : 'none',
        enabled, role,
        musicVoices: live.music,
        sfxVoices: live.sfx,
        ambientVoices: live.ambient,
        sfxGroups: groups.length,
        songs: songs.length,
        scene: sceneKey,
        rain: rain ? rain.level : 0,
        played: totalPlayed, stolen, rateLimited: limited,
        bpm: songs.find(s => !s.stopAt)?.st.bpm || 0,
        musicGain: nodes?.music.gain.value,
        duckGain: nodes?.duck.gain.value,
        level,
      }
    },

    destroy() {
      if (destroyed) return
      destroyed = true
      stopTimer()
      if (doc) doc.removeEventListener('visibilitychange', onVisibility)
      songs.length = 0
      groups.length = 0
      rain = null
      if (ctx) { try { ctx.close() } catch { /* 忽略 */ } }
      ctx = null; nodes = null
    },
  }
  return api
}

// 配乐：music 是「现在该放什么」——{ scene, rest } 合成配乐（rest 时压低），{ track, volume, cut } 放 mp3
// （cut：立刻停掉合成配乐），都没有就停（reset 时下次 mp3 从头载）。规则在 game.js 的 music() 里算；
// 同屏主机模式下 1P 座位页算好交给主机（couch.js）用主机这一份放，平时本页自己放。
export function musicPlayer(audio, song = new Audio()) {
  let track = ''
  return m => {
    if (!m.scene && !m.track) {
      song.pause()
      if (m.reset) track = ''
      audio.music(null)
      return
    }
    if (m.scene) {
      song.pause()
      track = ''
      audio.music(m.scene)
      if (m.rest) audio.duck(0.8, 1)
      return
    }
    audio.music(null, !!m.cut)
    if (m.track !== track) {
      song.src = './' + m.track + '.mp3'
      song.loop = true
      track = m.track
    }
    song.volume = m.volume
    if (song.paused) song.play().catch(() => {})
  }
}
