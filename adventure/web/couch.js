import { BUTTONS, gamepads, inputState, readPad, sample } from './pad.js'
import { createAudio, musicPlayer } from './audio.js'
import { createTalk, partnerMove, sharedStage } from './talk.js'
import { createTownBox, samePlay } from './town_shared.js'
import { createWarmup } from './warmup.js'

// 电视模式：?tv=1 强制开启，?tv=0 强制关闭；否则在「接了手柄 + 窗口 ≥ 1600px + 粗指针或无指针」时自动开启。
// 同屏 iframe 跟随父页面（iframe 只有半屏宽，不能自己按宽度判断）。电脑接电视时浏览器常报精细指针，那种情况用 ?tv=1。
;(function tvMode() {
  const q = new URLSearchParams(location.search), root = document.documentElement
  const parentTv = () => { try { return window.parent !== window && parent.document.documentElement.classList.contains('tv') } catch { return false } }
  const padOn = () => [...gamepads()].some(g => g && g.connected)
  // 设置里记住的「开 / 关」，两个座位共用这一个（同一块屏幕）。?tv= 仍然优先。
  const pref = () => { try { return localStorage.getItem('couch.prologue.tv') } catch { return null } }
  const want = () => q.get('tv') === '1' || parentTv() ||
    (q.get('tv') !== '0' && window.parent === window && (pref() === 'on' || (pref() !== 'off' && innerWidth >= 1600 &&
     matchMedia('(pointer: coarse), (pointer: none)').matches && padOn())))
  const apply = () => root.classList.toggle('tv', want())
  apply()
  window.prologueTv = apply
  for (const e of ['gamepadconnected', 'gamepaddisconnected', 'resize', 'storage']) addEventListener(e, apply)
  if (window.parent !== window) setInterval(apply, 2000)
})()
// 同屏双人：两个同源 iframe 各占一个座位。这里读手柄和键盘，每帧把输入和镜头交给两边。
// 两人在同一片野外时画面合成一张，离远了沿两人连线的中垂线自动分屏；进屋、换区域或对战时左右各半。
const frames = [document.getElementById('p1'), document.getElementById('p2')]
const api = i => {
  try { return frames[i].contentWindow?.couchApi || null } catch { return null }
}
// 主机画面（默认）：本页一块画布画两人的野外（core.js），两个 iframe 只当界面壳。?core=0 走原来的两层 iframe 各画各的。
const coreMode = new URLSearchParams(location.search).get('core') !== '0'
let hostCore = null
if (coreMode) {
  const canvas = document.createElement('canvas')
  canvas.id = 'world'
  canvas.setAttribute('aria-hidden', 'true')
  document.body.prepend(canvas)
  // 主机画面载入失败就退回各页自己画（座位页看不到 couchHost.core、也收不到镜头）。
  import('./core.js').then(m => {
    hostCore = m
    window.couchHost.core = m.events
    // 素材一直载不完（没失败也没好）就别让座位页一直透明等着：15 秒还没好就退回各页自己画。
    setTimeout(() => { if (hostCore === m && !m.isReady()) dropCore('host init timed out') }, 15000)
    return m.init()
  }).catch(e => dropCore(e))
}
// 退回原来的两层 iframe（各页自己画）：载入失败、初始化超时、或连续出错时。
function dropCore(why) {
  console.error('couch host renderer off:', why)
  if (!hostCore) return
  hostCore = window.couchHost.core = null
  const canvas = document.getElementById('world')
  if (canvas) canvas.hidden = true
}
let coreFails = 0

// 主机模式的声音（?core=0 时为 null）：本页一个 AudioContext 放两个座位的音效和 1P 的配乐，座位页不再各建一个。
// 配乐规则仍在 1P 座位页的 music() 里算（含 2P 战斗曲交给 1P），算好的「放什么」交来这里放；2P 不碰配乐。
// 音效按座位：声像 1P 偏左、2P 偏右，音量用座位自己的设置，限流分开记；2P 的音效不压低配乐（以前 2P 那份没有配乐可压）。
// 退回座位页自己画野外（dropCore）只关画面，声音和战场仍归本页，中途不换手，不会出现两份配乐。
const sound = coreMode ? (() => {
  const audio = createAudio({ stereo: false, prefix: 'couch.host.audio.', maxSfx: 24 })
  audio.setEnabled(false)
  audio.setVolumes({ master: 1, sfx: 1 })
  if (new URLSearchParams(location.search).has('debug')) window.__audio = audio
  const playMusic = musicPlayer(audio)
  let musicVolume = -1, ambientVolume = -1
  const unlock = () => audio.unlock().then(ok => {
    api(0)?.mixAudio?.()
    api(1)?.mixAudio?.()
    return ok
  })
  // 第一次在本页（或战场里）点一下、按个键就解锁；座位页里的手势由座位页转来（unlock）。
  const gesture = () => { if (audio.isEnabled() && audio.stats().state !== 'running') unlock() }
  for (const type of ['pointerdown', 'keydown']) addEventListener(type, gesture, { capture: true })
  return {
    gesture,
    play(seat, cue, o = {}, vol = { master: 1, sfx: 1 }) {
      return audio.play(cue, { ...o, channel: seat, pan: seat === 2 ? .65 : -.65,
        volume: (o.volume ?? 1) * vol.master * vol.sfx, duck: seat === 2 ? false : o.duck })
    },
    music(m, vol) {
      const v = vol.master * vol.music, amb = vol.master * vol.sfx
      if (v !== musicVolume || amb !== ambientVolume) audio.setVolumes({ music: (musicVolume = v), ambient: (ambientVolume = amb) })
      playMusic(m)
    },
    enable(on) { if (audio.isEnabled() !== on) audio.setEnabled(on) },
    unlock,
    state: () => audio.stats().state,
  }
})() : null

// 主机模式的战场（?core=0 时为 null）：每个座位一个外壳 arena-seat.html?couch=N（一直留着），战场 iframe 开在外壳里，
// 外壳的 prologueEngine 指回那个座位页的 engine。战场页按 parent 的网址认座位（声像、保留画面），所以战场构建不用改。
// 平时外壳按座位页里的占位（.engine.slot，同以前战场的 CSS）摆，盖在座位页上面；座位页盖在战场上的界面（倒计时、提示、弹窗）
// 由主机挖洞露出来，也照样点得到。共享合屏时出画面那个座位的战场直接摆在中间（#sharedSlot），不再每 32 ms 拷一帧。
// 编译仍排 queueArena 一个一个来，预热、复用、出错重开、35 秒超时都还在座位页的 engine 里。
const arenaShells = coreMode ? [1, 2].map(seat => {
  const el = document.createElement('iframe')
  el.className = 'arena'
  el.title = seat + 'P 对战场'
  el.allow = 'autoplay; gamepad'
  const ready = new Promise(resolve => { el.onload = resolve })
  el.src = './arena-seat.html?couch=' + seat
  document.body.appendChild(el)
  ready.then(() => {
    // 战场载好后在下两帧报「已上场」（parent.requestAnimationFrame）：外壳停在屏幕外时可能不跑帧，借本页的。
    el.contentWindow.requestAnimationFrame = cb => requestAnimationFrame(cb)
    el.contentWindow.cancelAnimationFrame = id => cancelAnimationFrame(id)
  })
  return { el, ready, frame: null, key: null }
}) : null
const arenas = arenaShells && {
  async open(seat, src, owner) {
    const s = arenaShells[seat - 1]
    await s.ready
    s.frame?.remove()
    s.el.contentWindow.prologueEngine = owner
    const f = (s.frame = s.el.contentDocument.createElement('iframe'))
    f.title = '对战场'
    f.className = 'engine'
    f.allow = 'autoplay'
    f.src = src
    // 在战场里点牌也算第一次手势（解锁声音）。
    f.addEventListener('load', () => { try { f.contentWindow.addEventListener('pointerdown', () => sound?.gesture(), true) } catch {} })
    s.el.contentDocument.body.appendChild(f)
    return f
  },
  close(seat, f) {
    const s = arenaShells[seat - 1]
    if (f && s.frame !== f) return f.remove()
    s.frame?.remove()
    s.frame = null
  },
}
const sharedSlot = document.getElementById('sharedSlot')
const r1 = v => Math.round(v * 10) / 10
// evenodd 下重叠的洞会互相抵消（断线卡片盖着倒计时、提示时按钮会被战场盖住），先切成互不重叠的矩形；切过的不留圆角。
function splitHoles(holes) {
  const out = []
  for (const hole of holes) {
    let parts = [hole]
    for (const [ox, oy, ow, oh] of out) parts = parts.flatMap(p => {
      const [x, y, w, h] = p, x2 = x + w, y2 = y + h
      const l = Math.max(x, ox), t = Math.max(y, oy), r = Math.min(x2, ox + ow), b = Math.min(y2, oy + oh)
      if (l >= r || t >= b) return [p]
      return [[x, y, w, t - y, 0], [x, b, w, y2 - b, 0], [x, t, l - x, b - t, 0], [r, t, x2 - r, b - t, 0]].filter(q => q[2] > 0 && q[3] > 0)
    })
    out.push(...parts)
  }
  return out
}
// 战场画布 1280 高里场地那一段（和 style.css 的 data-battle 一致）：上面是名牌条，下面是牌。
const FIELD_TOP = 90, FIELD_END = 968, FIELD_H = FIELD_END - FIELD_TOP
// 战场上给座位页的界面挖洞：整块减去每个圆角矩形（evenodd），坐标相对外壳。crop：放大的战场只露场地那一段。
function holesPath([l, t], w, h, holes, crop) {
  if (!holes.length && !crop) return 'none'
  const top = crop ? h * FIELD_TOP / 1280 : 0, end = crop ? h * FIELD_END / 1280 : h
  if (crop) holes = holes.map(([x, y, hw, hh, r]) => {
    const a = Math.max(y, t + top), b = Math.min(y + hh, t + end)
    return [x, a, hw, b - a, r]
  }).filter(hole => hole[3] > 0)
  let d = 'M0 ' + r1(top) + 'H' + r1(w) + 'V' + r1(end) + 'H0Z'
  for (const [x0, y0, hw, hh, r0] of splitHoles(holes)) {
    const x = r1(x0 - l), y = r1(y0 - t), x2 = r1(x + hw), y2 = r1(y + hh), r = r1(Math.min(r0, hw / 2, hh / 2))
    const a = 'A' + r + ' ' + r + ' 0 0 1 '
    d += 'M' + r1(x + r) + ' ' + y + 'H' + r1(x2 - r) + a + x2 + ' ' + r1(y + r) + 'V' + r1(y2 - r) + a + r1(x2 - r) + ' ' + y2 +
      'H' + r1(x + r) + a + x + ' ' + r1(y2 - r) + 'V' + r1(y + r) + a + r1(x + r) + ' ' + y + 'Z'
  }
  return "path(evenodd,'" + d + "')"
}
// 每帧摆两个座位的战场外壳。shared：共享合屏正在显示（出画面的座位 rendererSeat 摆中间，只露场地那一段，牌在两边座位页）。
function placeArenas(shared) {
  arenaShells.forEach((s, i) => {
    let st = null
    if (s.frame && shared && i === rendererSeat) {
      const r = sharedSlot.getBoundingClientRect(), h = r.width * 1280 / 720, above = h * FIELD_TOP / 1280
      st = { box: [r.left, r.top - above, r.width, h], vis: 'visible', op: '1', pe: 'none',
        clip: 'inset(' + r1(above) + 'px 0 ' + r1(h - above - r.height) + 'px)' }
    } else if (s.frame) {
      const x = api(i), slot = x && guard(() => x.arenaSlot?.())
      if (slot) {
        const f = frames[i].getBoundingClientRect(), [l, t, w, h] = slot.rect
        st = { box: [f.left + l, f.top + t, w, h], vis: slot.visible ? 'visible' : 'hidden', op: slot.opacity,
          pe: slot.active ? 'auto' : 'none', clip: holesPath(slot.rect, w, h, slot.holes, slot.crop) }
      }
    }
    const key = st && JSON.stringify(st)
    if (key === s.key) return
    s.key = key
    const css = s.el.style
    if (!st) {
      css.visibility = 'hidden'
      css.pointerEvents = 'none'
      return
    }
    const [l, t, w, h] = st.box.map(r1)
    Object.assign(css, { left: l + 'px', top: t + 'px', width: w + 'px', height: h + 'px', visibility: st.vis, opacity: st.op,
      pointerEvents: st.pe, clipPath: st.clip })
  })
}

// 一块键盘两个人：1P 左手 WASD、右手 F G R T；2P 右手方向键、左手 K L I O，两人的手不交叉。
const KEYS = [
  { up: 'KeyW', down: 'KeyS', left: 'KeyA', right: 'KeyD', a: ['KeyF', 'Space'], b: 'KeyG', x: 'KeyR', y: 'KeyT',
    lb: 'KeyQ', rb: 'KeyE', lt: 'KeyZ', rt: 'KeyC', back: 'Digit1', start: 'Tab' },
  { up: 'ArrowUp', down: 'ArrowDown', left: 'ArrowLeft', right: 'ArrowRight', a: 'KeyK', b: 'KeyL', x: 'KeyI', y: 'KeyO',
    lb: 'KeyU', rb: 'KeyP', lt: 'KeyJ', rt: 'KeyM', back: 'Digit0', start: ['Enter', 'NumpadEnter'] },
]
// taps 记住这一帧内按下又松开的键，短按也不会漏。
const held = new Set(), taps = new Set()
function bound(code) {
  return KEYS.some(map => Object.values(map).some(v => v === code || (Array.isArray(v) && v.includes(code))))
}
function keyEvent(e, down) {
  // 松键一律处理：按着 Cmd/Ctrl 时松开的键也要清掉，否则人物会一直走。
  if (!down) held.delete(e.code)
  if (e.metaKey || e.ctrlKey || e.altKey || !bound(e.code)) return
  e.preventDefault()
  if (down) {
    held.add(e.code)
    if (!e.repeat) taps.add(e.code)
  }
}
// 焦点只是在本页的两个 iframe 之间移动时不算离开；整页真正失焦才清掉按住的键。
function release() {
  setTimeout(() => {
    if (document.hasFocus()) return
    held.clear()
    taps.clear()
  }, 0)
}
// Godot startup compiles WebAssembly on the same WebKit page as both seats.
let arenaQueue = Promise.resolve()
window.couchHost = {
  key: keyEvent,
  blur: release,
  leave() {
    api(0)?.leave()
    api(1)?.leave()
  },
  setSound(on) {
    api(0)?.setSound(on)
    api(1)?.setSound(on)
  },
  // seat：排队的座位。那一页编译到一半刷新了，它的 start 永远不会结束：那页重新载入或 40 秒（比座位页 35 秒的超时长）就放行下一个，
  // 免得之后两人的战场都卡在「正在载入战场」（评审 N2，原来就有）。
  // 40 秒从轮到它时算起；还没轮到那页就换掉了，就不再替旧页开战场（会留下没人管的战场）。
  // 比对文档而不是只听 load：页面第一次载入慢时，排队之后也会来一次 load，那不算换页。
  queueArena(start, seat) {
    const el = seat ? frames[seat - 1] : null, page = el?.contentDocument
    const reloaded = () => !!el && el.contentDocument !== page
    arenaQueue = arenaQueue.then(async () => {
      if (reloaded()) return
      let timer, check
      const gone = new Promise(resolve => {
        timer = setTimeout(resolve, 40000)
        check = () => reloaded() && resolve()
        el?.addEventListener('load', check)
      })
      try { await Promise.race([start(), gone]) } finally {
        clearTimeout(timer)
        el?.removeEventListener('load', check)
      }
    }).catch(console.error)
    return arenaQueue
  },
  sound,
  arenas,
  covered: () => warm.covered,
  // 两个座位是不是在同一个房间里、各玩各的角色（同伴是 AI、掉线或在另一台设备上时不是）。
  paired() {
    const [one, two] = [0, 1].map(i => guard(() => api(i)?.info()))
    return !!(one?.joined && two?.joined && one.code === two.code && one.me !== two.me)
  },
  // 两个座位的过场拼成一幅时对齐用：这一步（key）第一次有座位来问时记下时刻，返回到现在过了多少毫秒。
  introClock(key) {
    if (!introSteps.has(key)) {
      if (introSteps.size > 30) introSteps.clear()
      introSteps.set(key, performance.now())
    }
    return performance.now() - introSteps.get(key)
  },
  // 战斗过场的开场底图：主机画布上这个座位那一半此刻的画面（对战时一律左右分屏）。主机没在画时为 null。
  snapshot(seat) {
    const src = document.getElementById('world')
    if (!hostCore || !src || src.hidden || !src.width) return null
    const out = document.createElement('canvas'), half = Math.floor(src.width / 2)
    out.width = half; out.height = src.height
    out.getContext('2d').drawImage(src, seat === 2 ? src.width - half : 0, 0, half, src.height, 0, 0, half, src.height)
    return out
  },
}
addEventListener('keydown', e => keyEvent(e, true))
addEventListener('keyup', e => keyEvent(e, false))
addEventListener('blur', release)
document.addEventListener('visibilitychange', () => document.hidden && release())

const down1 = k => held.has(k) || taps.has(k)
const keyDown = v => (Array.isArray(v) ? v.some(down1) : down1(v))
function readKeys(map) {
  const out = { x: keyDown(map.right) - keyDown(map.left), y: keyDown(map.down) - keyDown(map.up), held: {} }
  for (const k of Object.keys(BUTTONS)) out.held[k] = keyDown(map[k])
  return out
}
const controls = [inputState(), inputState()]
function input(i, raw, now) {
  const p = sample(controls[i], raw, now)
  p.press.back = false
  return p
}

// 手柄按 gamepad.index 固定绑定座位：先按键的手柄先占 1P，拔掉后只空出自己的座位，不会串到另一人。
const seats = [null, null], keyboardAt = [-Infinity, -Infinity]
// onPad：这个座位此刻听手柄还是键盘；seen：两样东西上一帧各按着什么。
const IDLE = { x: 0, y: 0, held: {} }
const onPad = [false, false], seen = [{ keys: IDLE, pad: IDLE }, { keys: IDLE, pad: IDLE }]
function bindPads(now) {
  const all = gamepads()
  const live = i => all[i] && all[i].connected
  seats.forEach((index, s) => { if (index != null && !live(index)) seats[s] = null })
  for (const g of all) {
    if (!g || !g.connected || seats.includes(g.index)) continue
    const woke = g.buttons.some(b => b.pressed) || g.axes.some(v => Math.abs(v) > 0.5)
    // 优先占一个最近 10 秒没人用键盘的空座位，不把正在用键盘的人挤掉。
    const open = [0, 1].filter(s => seats[s] == null)
    const free = open.find(s => now - keyboardAt[s] > 10000) ?? open[0]
    if (woke && free != null) {
      seats[free] = g.index
      const pad = readPad(g)
      controls[free] = inputState(pad.held) // 唤醒手柄的那一下不算操作
      seen[free] = { keys: seen[free].keys, pad }
      onPad[free] = true
    }
  }
  return seats.map(index => (index == null ? null : all[index]))
}

const sharedArena = document.getElementById('sharedArena')
const sharedContext = sharedArena.getContext('2d', { alpha: false })
const sharedHeader = document.getElementById('sharedBattleHeader')
const sharedTitle = document.getElementById('sharedBattleTitle')
const sharedToggle = document.getElementById('sharedBattleToggle')
let sharedId = '', splitMatch = '', sharedDrawAt = 0, checkedSource = null, sharedWaitAt = 0
let rendererSeat = 0, pendingSource = null
const introSteps = new Map()
sharedToggle.onclick = () => {
  splitMatch = splitMatch === sharedId ? '' : sharedId
  sharedWaitAt = performance.now()
}

function sharedLayout(a, b, one, two, now) {
  const match = one?.sharedMatch
  const same = !!(match && two?.sharedMatch?.id === match.id && one.code === two.code)
  if (same && sharedId !== match.id) {
    sharedWaitAt = now
    // A mid-battle join keeps the engine already running, including a 2P host.
    rendererSeat = two.rendererActive && !one.rendererActive ||
      !one.rendererActive && two.rendererLoaded && !one.rendererLoaded ? 1 : 0
  }
  sharedId = same ? match.id : ''
  if (!same) {
    // A seat that remains in combat after the other leaves needs its own view.
    if (one?.sharedMatch && (one.controlsOnly || !two?.joined || one.code !== two.code)) {
      a.chooseBattleRenderer(one.fightId, true)
    }
    if (two?.sharedMatch && (two.controlsOnly || !one?.joined || one.code !== two.code)) {
      b.chooseBattleRenderer(two.fightId, true)
    }
    splitMatch = ''
    checkedSource = null
    pendingSource = null
  }
  if (sharedHeader.hidden === same) sharedHeader.hidden = !same
  if (same && (one.controlsAvailable === false || two.controlsAvailable === false)) splitMatch = sharedId
  const combined = same && splitMatch !== sharedId
  if (same) {
    const title = match.duel ? '双人对战' : '共同挑战'
    const toggle = combined ? '分屏' : '合屏'
    if (sharedTitle.textContent !== title) sharedTitle.textContent = title
    if (sharedToggle.textContent !== toggle) sharedToggle.textContent = toggle
    // Choose roles before either engine waits for the other seat to mount.
    a.chooseBattleRenderer(sharedId, !combined || rendererSeat === 0)
    b.chooseBattleRenderer(sharedId, !combined || rendererSeat === 1)
  }
  let active = combined && one.sharedReady && two.sharedReady
  if (active) {
    const source = (rendererSeat === 0 ? a : b).arenaCanvas()
    try {
      if (!source?.width || !source.height) throw Error('Arena unavailable')
      if (source !== pendingSource) {
        pendingSource = source
        sharedWaitAt = now
      }
      // 主机自己摆战场时不再每 32 ms 拷一帧，换了画面来源才拷一次，看是不是全黑（画不出来就分屏）。
      if (source !== checkedSource || (!arenaShells && now - sharedDrawAt >= 32)) {
        // Only the battlefield band is shown; the names and cards around it are HTML panels.
        sharedContext.drawImage(source, 0, source.height * FIELD_TOP / 1280, source.width, source.height * FIELD_H / 1280, 0, 0, 720, FIELD_H)
        sharedDrawAt = now
        if (source !== checkedSource) {
          const points = [[180,240],[360,480],[540,720]].map(([x,y])=>[...sharedContext.getImageData(x,y,1,1).data])
          if (points.every(p => p[0] < 4 && p[1] < 4 && p[2] < 4)) {
            if (now - sharedWaitAt > 1800) throw Error('Shared arena is not drawable')
            active = false
          } else checkedSource = source
        }
      }
    } catch (error) {
      console.warn(error)
      splitMatch = sharedId
      active = false
    }
  }
  const copy = active && !arenaShells
  if (sharedArena.hidden === copy) sharedArena.hidden = !copy
  a?.sharedBattleLayout(active)
  b?.sharedBattleLayout(active)
  return active
}

// 两人在看同一段对话：合成一个（talk.js）。谁翻页另一边都跟上；谁选了，按 partnerMove 决定另一边要不要跟着。
const talkBox = createTalk(i => api(0)?.talkPress(i))
function shareTalk(a, b, one, two) {
  if (!a || !b) {
    // 另一边的页面没了（刷新、没载进来）：把这边自己的框放出来，别一直藏着。
    (a || b)?.talkTogether(null)
    return talkBox.hide()
  }
  const pair = one?.joined && two?.joined && one.code === two.code && one.me !== two.me
  const stage = pair ? sharedStage(a.talk(), b.talk()) : -1
  const picked = other => (id, cmd) => {
    const move = partnerMove(id, cmd)
    if (move) guard(() => other.talkPartner(id, move === 'close' ? 'dismiss' : cmd))
  }
  a.talkTogether(stage < 0 ? null : picked(b))
  b.talkTogether(stage < 0 ? null : picked(a))
  if (stage < 0) return talkBox.hide()
  for (const seat of [a, b]) if (seat.talk().stage < stage) seat.talkGo(stage)
  talkBox.show(a.talk(), b.talk())
}

// 两人在玩枫桥镇的同一局小活动：合成正中一个大面板（town_shared.js）。各玩各的、一边走开了就各回各的那半边。
const townBox = createTownBox((seat, k) => api(seat - 1)?.townPress(k))
function shareTown(a, b, one, two) {
  const pair = a && b && one?.joined && two?.joined && one.code === two.code && one.me !== two.me
  const ta = pair ? a.town() : null, tb = pair ? b.town() : null, on = samePlay(ta, tb)
  a?.townShare(on, tb?.steer)
  b?.townShare(on, ta?.steer)
  if (on) townBox.show(ta, tb)
  else townBox.hide()
}

let joinAt = 0, joinWait = 3000
// 合屏时每人的 HUD 和弹窗放在自己此刻在屏幕上的那一侧：分割线沿两人连线的中垂线转，
// 1P 走到 2P 右边后，1P 的弹窗也该跟到右半边，不能留在原先的左半边。
// 刚合屏时按当下左右分；之后左右差超过两格（48 世界像素）才换边，免得两人上下站着时来回跳；
// 任何一边开着菜单、对话或剧情时不换，免得正在操作的界面突然跳走。
const SWAP_AT = 48
let swapped = false, wasMerged = false
function halves(merged, one, two, f1) {
  const a = f1?.pos?.[one?.me], b = f1?.pos?.[two?.me]
  if (merged && a && b) {
    const dx = b[0] - a[0]
    // 刚合屏：开着菜单的留在原来那半边（分屏时 1P 左、2P 右），不跳走（评审 R5-28）。
    if (!wasMerged) swapped = !one.menu && !two.menu && dx < 0
    else if (!one.menu && !two.menu && (swapped ? dx > SWAP_AT : dx < -SWAP_AT)) swapped = !swapped
  }
  wasMerged = merged
  if (!merged) return ['', '']
  return swapped ? ['right', 'left'] : ['left', 'right']
}
function frame(now) {
  requestAnimationFrame(frame)
  try {
    step(now)
  } catch (e) {
    console.error(e)
  }
}
function guard(fn) {
  try {
    return fn()
  } catch (e) {
    console.error(e)
    return null
  }
}
// 刚按下一个键，或刚把方向推过半（摇杆轻微漂移不算）。
const pushed = raw => Math.abs(raw.x) > 0.5 || Math.abs(raw.y) > 0.5
const fresh = (raw, old) => (pushed(raw) && !pushed(old)) || Object.keys(raw.held).some(k => raw.held[k] && !old.held[k])
// 预热的是 1P 的战场，但两边的战场排同一条队（queueArena）：哪边开打都要马上放行，否则另一边会一直等在后面。
// 每次现取 1P 那页的开关，那页刷新过也不会拿着旧的。
const engine1 = () => api(0)?.warmEngine
const warm = createWarmup({
  open: () => engine1()?.open(),
  held: () => !!engine1()?.held(),
  go: () => engine1()?.go(),
  loaded: () => !!engine1()?.loaded(),
  failed: () => !!engine1()?.failed(),
  fighting: () => [0, 1].some(i => guard(() => api(i)?.warmEngine.fighting())),
})
let heldUnder = []
function step(now) {
  const pads = bindPads(now)
  // 手柄和键盘都能操作自己的座位，谁刚按下就听谁的：碰过一下手柄，不能让这个座位的键盘从此没反应；
  // 键盘有个键没收到松开（macOS 按着 Cmd 时会丢），也不能让手柄没反应。
  const raws = [0, 1].map(i => {
    const keys = readKeys(KEYS[i]), stick = pads[i] ? readPad(pads[i]) : null
    const typing = !!(keys.x || keys.y || Object.values(keys.held).some(Boolean))
    if (typing) keyboardAt[i] = now
    const before = onPad[i], old = seen[i]
    if (!stick) onPad[i] = false
    else if (fresh(stick, old.pad)) onPad[i] = true
    else if (fresh(keys, old.keys)) onPad[i] = false
    else if (!typing && (pushed(stick) || now - keyboardAt[i] > 10000)) onPad[i] = true // 键盘松开了、摇杆还推着：接着走
    // 换过去的那一刻，本来就按着的键不算新按下。
    if (before !== onPad[i]) {
      controls[i].last = (onPad[i] ? old.pad : old.keys).held
      controls[i].dir = ''
    }
    seen[i] = { keys, pad: stick || IDLE }
    return onPad[i] ? stick : keys
  })
  taps.clear()
  // 加载画面盖着时按键不给座位；没盖着时记下「刚动过」，免得正走着路时启动战场。
  if (warm.covered) {
    // 盖着时就按住的键，画面收起后不算新按下，免得误点「准备」或选中伙伴。
    raws.forEach((r, i) => { heldUnder[i] = r.held })
    raws.fill(IDLE)
  } else {
    if (heldUnder[0]) {
      controls.forEach((c, i) => { c.last = heldUnder[i] })
      heldUnder = []
    }
    if (raws.some(r => pushed(r) || Object.values(r.held).some(Boolean))) warm.touch()
  }
  const a = api(0), b = api(1)
  const one = a && guard(() => a.info()), two = b && guard(() => b.info())
  const sharedSound = a?.soundState()
  if (sharedSound && b) {
    const secondSound = b.soundState()
    if (sharedSound.enabled !== secondSound.enabled) b.setSound(sharedSound.enabled)
    a.sharedBattle(secondSound.battle)
  }
  const p1 = input(0, raws[0], now), p2 = input(1, raws[1], now)
  if (a) guard(() => a.input(p1, onPad[0]))
  if (b) guard(() => b.input(p2, onPad[1]))
  guard(() => shareTalk(a, b, one, two))
  guard(() => shareTown(a, b, one, two))
  // 1P 真正进了房间，2P 才跟进；加入失败（单人存档、座位被占）就逐次拉长间隔，最多 60 秒试一次。
  if (one?.joined && two && !two.online && now > joinAt) {
    joinAt = now + joinWait
    joinWait = Math.min(60000, joinWait * 2)
    b.join(one.code)
  }
  if (two?.joined) joinWait = 3000
  if (one && !one.online) {
    // 1P 回到标题：2P 跟着离开（或收起「进不来」的提示），下次 1P 进房间时马上跟进，不接着上次拉长的间隔等。
    if (two?.online || two?.refused) b.leave()
    joinAt = 0
    joinWait = 3000
  }
  const f1 = one?.field, f2 = two?.field
  // 主机画面：合不合屏看两个座位的状态（主机自己的区域和位置），不看各层的 field 信息。
  // 主机模块还没载到或载入失败（hostCore 为空）时整帧走原来的两层 iframe，照样能合屏（评审 N3）。
  const useCore = !!(coreMode && hostCore)
  const ss = useCore ? [a && guard(() => a.seatState()), b && guard(() => b.seatState())] : null
  const merged = useCore ? !!hostCore.mergeable(ss[0], ss[1]) : !!(f1 && f2 && f1.pos && f2.pos && !one.fight && !two.fight && f1.region === f2.region && f1.region >= 0 &&
    !f1.apart && !f2.apart && !f1.indoor && !f2.indoor && one.code === two.code)
  const shared = sharedLayout(a,b,one,two,now)
  const layout = shared ? 'shared-battle' : merged ? 'merged' : 'fixed'
  if (document.body.className !== layout) document.body.className = layout
  if (arenaShells) placeArenas(shared)
  if (one?.joined && two?.joined && [one.kind, two.kind].every(kind => ['lobby', 'pick', 'field'].includes(kind)) &&
      !one.hasRenderer && !two.hasRenderer) {
    // 第一次盖着加载画面预热；开始过却两边都没有战场，说明出错重开或 1P 那页刷新过，照旧直接载。
    if (warm.started) a.prewarmBattle()
    else warm.begin()
  }
  const tags = one?.joined && two?.joined && one.code === two.code && one.me !== two.me ? { [one.me]: '1P', [two.me]: '2P' } : null
  if (useCore) {
    const side = halves(merged, one, two, { pos: hostCore.positions() })
    coreFrame([a, b], ss, merged, shared, tags)
    if (a) guard(() => a.half(side[0]))
    if (b) guard(() => b.half(side[1]))
    return
  }
  const prompts = merged ? { [one.me]: f1.act || '', [two.me]: f2.act || '' } : null
  // 动作目标的轮廓也一样：两层都画两个人的（上层只画自己那一半，接缝另一边的轮廓不能丢）。
  const focus = merged ? { [one.me]: f1.focus || null, [two.me]: f2.focus || null } : null
  const talks = merged ? [f1.talk, f2.talk] : null
  const side = halves(merged, one, two, f1)
  if (a) guard(() => {
    a.camera(merged ? { pts: f1.pos, tags, prompts, focus, top: false, talks } : { tags })
    a.half(side[0])
  })
  if (b) guard(() => {
    b.camera(merged ? { pts: f1.pos, tags, prompts, focus, top: true, talks, holes: (a && guard(() => a.hud())) || [] } : { tags })
    b.half(side[1])
  })
}
// 主机画面的一帧：主机画哪几个座位、各自的镜头，画完把镜头交回座位页（点地图、小地图、提示位置用）。
// 合屏时两人整屏各一个镜头，1P 不裁，2P 只画自己那一半（接缝两边一致）；分屏时各画在自己 iframe 的位置上。
// 在对战、大厅、选伙伴、没连上的座位不画，由座位页自己显示；两边房间不同（或座位号相同）时主机只画 1P。
// 主机还在载入素材、或这片区域还没进好时也算主机在画（座位页透明、不自己画），免得座位页先建一遍地形。
function coreFrame(apis, ss, merged, shared, tags) {
  const draw = [0, 1].map(i => (!shared && ss[i]?.world ? ss[i] : null))
  if (draw[0] && draw[1] && (draw[0].code !== draw[1].code || draw[0].me === draw[1].me)) draw[1] = null
  const both = (k, none) => ({ [ss[0]?.me]: ss[0]?.[k] || none, [ss[1]?.me]: ss[1]?.[k] || none })
  const seats = draw.map((s, i) => {
    if (!s) return null
    const cam = { tags, target: s.target ?? null,
      prompts: merged ? both('act', '') : { [s.me]: s.act || '' },
      focus: merged ? both('focus', null) : { [s.me]: s.focus || null },
      talks: merged ? [ss[0].talk, ss[1].talk] : [s.talk] }
    if (merged) return { ss: s, cam: { ...cam, split: true, clip: i === 1 }, shared: i === 1 && hostCore.indoorShared(s) }
    const r = frames[i].getBoundingClientRect()
    return { ss: s, rect: [r.left, r.top, r.width, r.height], cam }
  })
  // 对战中、打完的结算画面（wildResult 等）都留着区域，回到野外不用重进、不闪一帧空白和淡入；回大厅、选伙伴、断线才放掉（评审 N2）。
  const keep = ss.filter((s, i) => s && !seats[i] && !['lobby', 'pick'].includes(s.state.scene.kind)).map(s => s.me)
  let views = null
  try {
    views = hostCore.render(seats, keep)
    coreFails = 0
  } catch (e) {
    // 偶尔一帧出错照常退给座位页自己画；连着 30 帧（约半秒）都出错就整个关掉主机画面，不再每帧刷错误。
    if (++coreFails === 1) console.error(e)
    if (coreFails >= 30) dropCore(e)
    views = [null, null]
  }
  apis.forEach((x, i) => x && guard(() => {
    x.view(views[i])
    // 主机不画的座位自己画，镜头照分屏时那样只给标签。
    x.camera(views[i] ? null : { tags })
  }))
}
requestAnimationFrame(frame)
