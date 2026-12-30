import { tr, translatePage } from './i18n.js'
import { BUTTONS, gamepads, inputState, readPad, sample } from './pad.js'
import { createAudio, musicPlayer } from './audio.js'
import { createTalk, friendMove, goOnFrom, sharedStage, waitsForCard } from './talk.js'
import { boxPlace } from './world/box_place.js'
import { createSides } from './world/couch_sides.js'
import { createTownBox, samePlay } from './town_shared.js'
import { createWarmup, pairWarmup } from './warmup.js'
import { createCouchCamera } from './photo/couch_camera.js'
import { keepCore } from './world/couch_core.js'
import { createSeeThrough, inPixels } from './field/see_through.js'
import './ui_size.js'
import { splitBattle } from './photo/split_battle.js'

// Couch play: two same-origin iframes, one per seat. This page reads controllers and keyboard and
// hands input and cameras to both every frame. In the same outdoor region the views merge,
// splitting along the perpendicular bisector between the players when they part; interiors,
// different regions and battles use left and right halves.
translatePage()
const frames = [document.getElementById('p1'), document.getElementById('p2')]
const api = i => {
  try { return frames[i].contentWindow?.couchApi || null } catch { return null }
}
// Host rendering (default): one canvas here draws the field for both players (core.js) and the
// iframes are only interface. With ?core=0 each iframe draws its own field.
const coreMode = new URLSearchParams(location.search).get('core') !== '0'
let hostCore = null, hosting = null
if (coreMode) {
  const canvas = document.createElement('canvas')
  canvas.id = 'world'
  canvas.setAttribute('aria-hidden', 'true')
  document.body.prepend(canvas)
  // The canvas is hidden while the seats draw for themselves: they see no couchHost.core then and receive no
  // camera (world/couch_core.js).
  hosting = keepCore({
    load: () => import('./core.js'),
    up(m) { hostCore = m; window.couchHost.core = m.events; canvas.hidden = false },
    down(why) { console.error('couch host renderer rests:', why); hostCore = window.couchHost.core = null; canvas.hidden = true },
  })
}

// Sound in host mode (null with ?core=0): one AudioContext here plays both seats' effects and 1P's
// music. The rules for what to play stay in 1P's page (sound.js), including 2P's battle track; 2P
// never touches music. Effects are panned per seat, use that seat's volume and throttle separately;
// 2P's do not duck the music. Without the host's picture sound and arenas stay here, so
// music can never play twice.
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
  // The first press here or in an arena unlocks sound; seats forward their own gestures via unlock.
  const gesture = () => { if (audio.isEnabled() && audio.stats().state !== 'running') unlock() }
  for (const type of ['pointerdown', 'keydown']) addEventListener(type, gesture, { capture: true })
  return {
    gesture,
    play(seat, cue, o = {}, vol = { master: 1, sfx: 1 }) {
      return audio.play(cue, { ...o, channel: seat, pan: o.pan ?? ((seat === 2) === swapped ? -.65 : .65),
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

// Arenas in host mode (null with ?core=0): each seat has a permanent shell,
// arena-seat.html?couch=N, holding the arena iframe, whose prologueEngine points back to that
// seat's engine. The arena page identifies its seat from the parent URL, so the arena build needs
// no changes. A shell follows the placeholder (.engine.slot) in its seat page and covers that page;
// interface that belongs on top (countdown, toasts, dialogs) shows through holes and stays
// clickable. In a shared battle the rendering seat's arena moves to #sharedSlot. Compilation still
// queues through queueArena; warm-up, reuse, recovery and the 35 s timeout stay in the seat's
// engine.
const arenaShells = coreMode ? [1, 2].map(seat => {
  const el = document.createElement('iframe')
  el.className = 'arena'
  el.title = tr('{seat}P 对战场', { seat })
  el.allow = 'autoplay; gamepad'
  const ready = new Promise(resolve => { el.onload = resolve })
  el.src = './arena-seat.html?couch=' + seat
  document.body.appendChild(el)
  ready.then(() => {
    // A loaded arena reports itself mounted two frames later through parent.requestAnimationFrame.
    // A shell parked off-screen may get no frames, so lend it this page's.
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
    f.title = tr('对战场')
    f.className = 'engine'
    f.allow = 'autoplay'
    f.src = src
    // Clicking a card inside the arena also counts as the first gesture that unlocks sound.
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
// Overlapping holes cancel out under evenodd (a disconnect card over the countdown would be covered
// by the arena), so cut them into disjoint rectangles; cut ones lose their rounded corners.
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
// The field part of the 1280-high arena canvas, matching data-battle in the CSS: name plates above,
// cards below.
const FIELD_TOP = 90, FIELD_END = 968, FIELD_H = FIELD_END - FIELD_TOP
// Clip path with holes for the seat's interface: the full box minus each rounded rectangle
// (evenodd), relative to the shell. crop keeps only the field part of an enlarged arena.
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
// Places both arena shells every frame. shared: the shared battle is showing, so rendererSeat's
// arena sits in the middle, cropped to the field, with the cards in the seat pages.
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

// Two people on one keyboard: 1P uses WASD and F G R T, 2P the arrows and K L I O, so hands never
// cross.
const KEYS = [
  { up: 'KeyW', down: 'KeyS', left: 'KeyA', right: 'KeyD', a: ['KeyF', 'Space'], b: 'KeyG', x: 'KeyR', y: 'KeyT',
    lb: 'KeyQ', rb: 'KeyE', lt: 'KeyZ', rt: 'KeyC', back: 'Digit1', start: 'Tab' },
  { up: 'ArrowUp', down: 'ArrowDown', left: 'ArrowLeft', right: 'ArrowRight', a: 'KeyK', b: 'KeyL', x: 'KeyI', y: 'KeyO',
    lb: 'KeyU', rb: 'KeyP', lt: 'KeyJ', rt: 'KeyM', back: 'Digit0', start: ['Enter', 'NumpadEnter'] },
]
// taps keeps keys pressed and released within one frame, so short presses are not lost.
const held = new Set(), taps = new Set()
function bound(code) {
  return KEYS.some(map => Object.values(map).some(v => v === code || (Array.isArray(v) && v.includes(code))))
}
function keyEvent(e, down) {
  // Always process key-up, even with Cmd/Ctrl held, or the character would keep walking.
  if (!down) held.delete(e.code)
  if (e.metaKey || e.ctrlKey || e.altKey || !bound(e.code)) return
  e.preventDefault()
  if (down) {
    held.add(e.code)
    if (!e.repeat) taps.add(e.code)
  }
}
// Focus moving between this page's iframes is not a blur; only release keys when the page loses
// focus.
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
  // seat is the queued seat. If its page reloads mid-compile, start never settles, so a reload or
  // 40 s (longer than the seat's own 35 s timeout) lets the next one through; otherwise both arenas
  // would hang. The 40 s run from its turn, and a page replaced before its turn is skipped, since
  // its arena would have no owner. Compare documents rather than listen for load: a slow first load
  // also fires load after queueing and is not a replacement.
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
  // Whether both seats are in one room with different characters. False with an AI partner, a
  // dropped connection, or the partner on another device.
  paired() {
    const [one, two] = [0, 1].map(i => guard(() => api(i)?.info()))
    return !!(one?.joined && two?.joined && one.code === two.code && one.me !== two.me)
  },
  // Aligns an intro shared by both seats: remembers when a seat first asked for this step and
  // returns the ms since.
  introClock(key) {
    if (!introSteps.has(key)) {
      if (introSteps.size > 30) introSteps.clear()
      introSteps.set(key, performance.now())
    }
    return performance.now() - introSteps.get(key)
  },
  // Opening shot for the battle intro: this seat's side of the host canvas right now (battles
  // always split left and right). Null when the host is not drawing.
  snapshot(seat) {
    const src = document.getElementById('world')
    if (!hostCore || !src || src.hidden || !src.width) return null
    const out = document.createElement('canvas'), half = Math.floor(src.width / 2)
    out.width = half; out.height = src.height
    out.getContext('2d').drawImage(src, (seat === 2) === swapped ? 0 : src.width - half, 0, half, src.height, 0, 0, half, src.height)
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
  for (const k of [...Object.keys(BUTTONS), 'left', 'right']) out.held[k] = keyDown(map[k])
  return out
}
// One picture of the whole screen, whoever presses (not while they fight): Back / Share on a controller, 1 or 0 on the
// keyboard (P is 2P's ball key).
const camera = createCouchCamera({ pads: () => seats.some(index => index != null), frames, api, sound: () => sound?.play(1, 'shutter', { pan: 0 }) })
const controls = [inputState(), inputState()]
function input(i, raw, now) {
  const p = sample(controls[i], raw, now)
  if (p.press.back && !guard(() => api(i)?.inBattle?.())) camera.take()
  p.press.back = false
  return p
}

// Controllers bind to a seat by gamepad.index: the first one used takes 1P, and unplugging frees
// only its own seat.
const seats = [null, null], keyboardAt = [-Infinity, -Infinity]
// onPad: whether this seat currently listens to its controller or the keyboard. seen: what each
// held last frame.
const IDLE = { x: 0, y: 0, held: {} }
const onPad = [false, false], seen = [{ keys: IDLE, pad: IDLE }, { keys: IDLE, pad: IDLE }]
function bindPads(now) {
  const all = gamepads()
  const live = i => all[i] && all[i].connected
  seats.forEach((index, s) => { if (index != null && !live(index)) seats[s] = null })
  for (const g of all) {
    if (!g || !g.connected || seats.includes(g.index)) continue
    const woke = g.buttons.some(b => b.pressed) || g.axes.some(v => Math.abs(v) > 0.5)
    // Prefer a free seat whose keyboard has been idle for 10 s, so nobody typing is pushed out.
    const open = [0, 1].filter(s => seats[s] == null)
    const free = open.find(s => now - keyboardAt[s] > 10000) ?? open[0]
    if (woke && free != null) {
      seats[free] = g.index
      const pad = readPad(g)
      controls[free] = inputState(pad.held) // the press that wakes a controller is not an action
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
let rendererSeat = 0, pendingSource = null, headerAt = 0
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
  if (same && (one.controlsAvailable === false || two.controlsAvailable === false)) splitMatch = sharedId
  const combined = same && splitMatch !== sharedId
  if (same) {
    const title = match.duel ? tr('双人对战') : tr('共同挑战')
    const toggle = combined ? tr('分屏') : tr('合屏')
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
      // With arenas placed by the host, copy only when the source changes, to check for an
      // all-black picture (then split).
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
  // While the battle loads there is nothing to split yet, and it would cover the seats' bars.
  const titled = same && (active || splitMatch === sharedId)
  if (sharedHeader.hidden === titled) sharedHeader.hidden = !titled
  if (titled && now - headerAt > 400) {
    // Under the bar of the left side, which a large interface or a longer language makes higher.
    headerAt = now
    const left = document.getElementById(document.body.dataset.swapped === undefined ? 'p1' : 'p2')
    const bar = left?.contentDocument?.getElementById('encounterBar')?.getBoundingClientRect()
    sharedHeader.style.setProperty('--under', Math.max(76, Math.ceil(bar?.bottom || 0) + 8) + 'px')
  }
  const copy = active && !arenaShells
  if (sharedArena.hidden === copy) sharedArena.hidden = !copy
  a?.sharedBattleLayout(active)
  b?.sharedBattleLayout(active)
  return active
}

// Both players in the same conversation: merge it (talk.js). Turning a page moves both; after a
// choice, friendMove decides whether the other follows.
const sharedBox = boxPlace(() => { const el = document.getElementById('sharedTalk'); return el?.hidden ? null : el })
const talkBox = createTalk(i => api(0)?.talkPress(i), () => [api(0), api(1)])
let oneTalk = false // both read the same lines now
function shareTalk(a, b, one, two) {
  oneTalk = false
  if (!a || !b) {
    // The other page is gone (reloaded, not loaded): show this side's own box again.
    (a || b)?.talkWaits(false)
    ;(a || b)?.talkTogether(null)
    return talkBox.hide()
  }
  const pair = one?.joined && two?.joined && one.code === two.code && one.me !== two.me
  let stage = pair ? sharedStage(a.talk(), b.talk()) : -1
  const wait = waitsForCard(stage, a.cardWaits(), b.cardWaits())
  a.talkWaits(wait)
  b.talkWaits(wait)
  if (wait) return talkBox.hide()
  const from = stage < 0 ? stage : goOnFrom(a.talk(), b.talk())
  if (stage > from) {
    for (const seat of [a, b]) if (seat.talk().stage > from) seat.talkGo(from)
    stage = from
  }
  const cmds = a.talk()?.cmds || [] // now: the page of whoever picks is gone when they tell it
  const picked = other => (id, cmd) => {
    // A talk one started and the other listens to: a single answer counts for both.
    const heard = a.talk()?.mirror || b.talk()?.mirror
    const move = friendMove(id, cmd, cmds, other.talk()?.holds, heard)
    if (move) guard(() => other.talkPartner(id, move === 'close' ? 'dismiss' : move === 'mirror' ? move : cmd))
  }
  a.talkTogether(stage < 0 ? null : picked(b))
  b.talkTogether(stage < 0 ? null : picked(a))
  oneTalk = stage >= 0
  if (stage < 0) return talkBox.hide()
  for (const seat of [a, b]) if (seat.talk().stage < stage) seat.talkGo(stage)
  // One may have heard this line before; as long as it still comes for the friend, it comes for both.
  const left = Math.max(a.talk().left || 0, b.talk().left || 0)
  if (left > 100) for (const seat of [a, b]) seat.talkComing(left)
  // One press shows the rest of the line to both.
  if (a.talk().early || b.talk().early) for (const seat of [a, b]) seat.talkShown()
  talkBox.show(a.talk(), b.talk())
}

// Both players in the same Maple Bridge minigame: one large panel in the middle (town_shared.js).
// Separate games, or one walking off, go back to their own halves.
const townBox = createTownBox((seat, k) => api(seat - 1)?.townPress(k))
function shareTown(a, b, one, two) {
  const pair = a && b && one?.joined && two?.joined && one.code === two.code && one.me !== two.me
  const ta = pair ? a.town() : null, tb = pair ? b.town() : null, on = samePlay(ta, tb)
  a?.townShare(on)
  b?.townShare(on)
  if (on) townBox.show(ta, tb)
  else townBox.hide()
}

let joinAt = 0, joinWait = 3000
// Each player's half, HUD and dialogs keep their side of the screen (world/couch_sides.js), also in battles.
const sides = createSides()
let swapped = false // 1P is on the right
let joint = false // a battle of both, until its results are closed
const inBattle = q => !!q?.fight || ['wildFight', 'wildResult'].includes(q?.kind)
function halves(now, merged, one, two, at, apart) {
  const a = at?.[one?.me], b = at?.[two?.me], together = !!(merged && a && b)
  const both = [one, two], fighting = both.some(inBattle), taken = both.some(q => q?.menu || q?.busy || q?.told)
  const side = sides(now, together, a, b, { apart, open: both.some(q => q?.menu || q?.busy), told: both.some(q => q?.told), fight: fighting, fresh: !both.every(q => q?.joined && !['lobby', 'pick'].includes(q.kind)) })
  // In a battle of both 1P has the left half, as in the arena and on the keyboard, and keeps it on the page of the
  // results. Two battles of their own stay where they began: nothing moves until the last result is closed.
  if (one?.fight && two?.fight && one.fightId && one.fightId === two.fightId) {
    joint = true
    swapped = false
  } else if (!fighting && !(joint && taken)) {
    joint = false
    swapped = side // the rule of the map again
  }
  if (document.body.hasAttribute('data-swapped') !== swapped) document.body.toggleAttribute('data-swapped', swapped)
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
// A fresh key press, or a direction just pushed past half; ignores stick drift.
const pushed = raw => Math.abs(raw.x) > 0.5 || Math.abs(raw.y) > 0.5
const fresh = (raw, old) => (pushed(raw) && !pushed(old)) || Object.keys(raw.held).some(k => raw.held[k] && !old.held[k])
// The warm-up loads both arenas, one after the other through queueArena: starting one later, at
// that seat's first own battle, would freeze both players for seconds. A battle on either side must
// release the first at once or the other waits forever. Looked up every time, since a page may have
// reloaded.
const engines = () => [0, 1].map(i => api(i)?.warmEngine)
const warm = createWarmup(pairWarmup(engines), { longest: 45000 })
let heldUnder = []
function step(now) {
  const pads = bindPads(now)
  // Controller and keyboard can both drive a seat, and the last one pressed wins: touching the
  // controller must not disable the keyboard, and a key whose release was lost (macOS with Cmd
  // held) must not block the controller.
  const raws = [0, 1].map(i => {
    const keys = readKeys(KEYS[i]), stick = pads[i] ? readPad(pads[i]) : null
    const typing = !!(keys.x || keys.y || Object.values(keys.held).some(Boolean))
    if (typing) keyboardAt[i] = now
    const before = onPad[i], old = seen[i]
    if (!stick) onPad[i] = false
    else if (fresh(stick, old.pad)) onPad[i] = true
    else if (fresh(keys, old.keys)) onPad[i] = false
    else if (!typing && (pushed(stick) || now - keyboardAt[i] > 10000)) onPad[i] = true // keyboard released while the stick is still held: keep walking
    // Keys already held at the moment of switching are not new presses.
    if (before !== onPad[i]) {
      controls[i].last = (onPad[i] ? old.pad : old.keys).held
      controls[i].dir = ''
    }
    seen[i] = { keys, pad: stick || IDLE }
    return onPad[i] ? stick : keys
  })
  taps.clear()
  // While the loading cover is up, keys do not reach the seats; otherwise note the activity, so an
  // arena does not start while someone is walking.
  if (warm.covered) {
    // Keys held under the cover are not new presses once it lifts, or they would hit "ready" or a
    // partner.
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
  // 2P follows once 1P is really in a room. Failed joins (solo save, seat taken) back off up to 60
  // s.
  if (one?.joined && two && !two.online && now > joinAt) {
    joinAt = now + joinWait
    joinWait = Math.min(60000, joinWait * 2)
    b.join(one.code)
  }
  if (two?.joined) joinWait = 3000
  if (one && !one.online) {
    // 1P is back at the title: 2P leaves too, or drops its "cannot join" note, and the back-off
    // resets.
    if (two?.online || two?.refused) b.leave()
    joinAt = 0
    joinWait = 3000
  }
  const f1 = one?.field, f2 = two?.field
  // Host rendering: merging depends on both seats' states, not on each layer's field info. Until
  // the host module has loaded, or after it failed, whole frames take the two-iframe path, which
  // can merge too.
  const useCore = !!(coreMode && hostCore)
  const ss = useCore ? [a && guard(() => a.seatState()), b && guard(() => b.seatState())] : null
  // A small room is one picture that cannot be turned aside (world/split_view.js), so a result or an
  // evolution of one player takes the split by seats there.
  const merged = useCore ? !!hostCore.mergeable(ss[0], ss[1]) && !((one.covering || two.covering) && hostCore.indoorShared(ss[0])) : !!(f1 && f2 && f1.pos && f2.pos && !one.fight && !two.fight && f1.region === f2.region && f1.region >= 0 &&
    !f1.apart && !f2.apart && !f1.indoor && !f2.indoor && one.code === two.code)
  const shared = sharedLayout(a,b,one,two,now)
  // Before a save is chosen there is nothing to show twice: one picture, and a line for 2P.
  const title = !!(one && two && !one.joined && !two.joined && !one.online && !two.online && !two.refused)
  const layout = shared ? 'shared-battle' : merged ? 'merged' : title ? 'title' : 'fixed'
  if (document.body.className !== layout) document.body.className = layout
  const apart = !!(useCore && hostCore.apart())
  const side = halves(now, merged, one, two, useCore ? hostCore.positions() : f1?.pos, apart)
  // A cut runs between the two: a text for both is then said on each side (field/toast_place.js).
  if (document.body.hasAttribute('data-apart') !== (merged && apart)) document.body.toggleAttribute('data-apart', !!(merged && apart))
  ;[a, b].forEach((x, i) => x && guard(() => x.half(side[i], merged)))
  const beside = splitBattle([a, b].map(x => !!(x && guard(() => x.inBattle()))), swapped)
  if ((document.body.dataset.splitBattle || '') !== beside) {
    if (beside) camera.clear() // also when only one of the two begins to fight
    document.body.dataset.splitBattle = beside
    camera.refresh()
  }
  if (arenaShells) placeArenas(shared)
  if (one?.joined && two?.joined && [one.kind, two.kind].every(kind => ['lobby', 'pick', 'field'].includes(kind)) &&
      !one.hasRenderer && !two.hasRenderer) {
    // The first warm-up runs under the loading cover. Started before yet no arena left means
    // recovery or a reload of 1P's page: load directly.
    if (warm.started) a.prewarmBattle()
    else warm.begin()
  }
  const tags = one?.joined && two?.joined && one.code === two.code && one.me !== two.me ? { [one.me]: '1P', [two.me]: '2P' } : null
  if (useCore) {
    coreFrame([a, b], ss, merged, shared, tags, swapped ? 0 : 1)
    return
  }
  const prompts = merged ? { [one.me]: f1.act || '', [two.me]: f2.act || '' } : null
  // Outlines too: both layers draw both players' targets, so none is lost across the seam.
  const focus = merged ? { [one.me]: f1.focus || null, [two.me]: f2.focus || null } : null
  const talks = merged ? [f1.talk, f2.talk] : null, talkers = merged ? { [one.me]: f1.talk, [two.me]: f2.talk } : null
  if (a) guard(() => a.camera(merged ? { pts: f1.pos, tags, prompts, focus, top: false, talks, talkers } : { tags }))
  if (b) guard(() => b.camera(merged ? { pts: f1.pos, tags, prompts, focus, top: true, talks, talkers, holes: (a && guard(() => a.hud())) || [] } : { tags }))
}
// One host frame: decide which seats to draw and their cameras, then hand the cameras back (for map
// taps, minimap and prompts). Merged: two full-size cameras, 1P unclipped, 2P only its half. Split:
// each at its iframe's position. Seats in battle, lobby, partner choice or offline show themselves;
// with different rooms, or the same seat number, the host only draws 1P. While assets or the region
// are loading the host still counts as drawing, so the seat does not build terrain it will not
// need.
const letThrough = createSeeThrough([['#photoButton', '#photoButton']])
function coreFrame(apis, ss, merged, shared, tags, right) {
  const draw = [0, 1].map(i => (!shared && ss[i]?.world ? ss[i] : null))
  if (draw[0] && draw[1] && (draw[0].code !== draw[1].code || draw[0].me === draw[1].me)) draw[1] = null
  const both = (k, none) => ({ [ss[0]?.me]: ss[0]?.[k] || none, [ss[1]?.me]: ss[1]?.[k] || none })
  // Measured at most four times a second. Merged, both seats' pages lie over the same picture.
  const buttonsOf = (list, width) => view => list.flatMap(x => x && guard(() => x.hud()) || [])
    .filter(r => !r[4]) // the text box and the chapter card make way themselves (field/toast_place.js, card_place.js)
    .map(([l, t, w, h]) => [view.x + l * view.w / width, view.y + t * view.w / width, view.x + (l + w) * view.w / width, view.y + (t + h) * view.w / width])
  // The dialogue boxes on it, for the camera: the one for both, or each page's own.
  const boxesOf = (list, left, width) => view => {
    const k = view.w / width, both = sharedBox()
    const rects = both.length ? both.map(([l, t, r, b]) => [l - left, t, r - left, b]) : list.flatMap((x, i) => (x && guard(() => x.talkBox()) || []).map(q => Object.assign([...q], { seat: ss[i]?.me })))
    // seat: whose own box it is; one for both has none.
    return rects.map(({ seat, 0: l, 1: t, 2: r, 3: b }) => Object.assign([view.x + l * k, view.y + t * k, view.x + r * k, view.y + b * k], { seat }))
  }
  // What is open for one player: the halves make room for the other one.
  const windowsOf = view => apis.flatMap((x, i) => (x && guard(() => x.windows()) || []).map(r => ({ seat: ss[i].me, rect: r.map(v => v * view.w / innerWidth) })))
  const seats = draw.map((s, i) => {
    if (!s) return null
    const cam = { tags, target: s.target ?? null,
      prompts: merged ? both('act', '') : { [s.me]: s.act || '' },
      focus: merged ? both('focus', null) : { [s.me]: s.focus || null },
      talks: merged ? [ss[0].talk, ss[1].talk] : [s.talk],
      ...merged && { talkers: both('talk', null), oneTalk, stages: both('stage', null), targets: [ss[0].target, ss[1].target] } }
    if (merged) return { ss: s, cam: { ...cam, controls: buttonsOf(apis, innerWidth), talkBoxes: boxesOf(apis, 0, innerWidth), windows: windowsOf, right: ss[right]?.me, split: true, clip: i === 1 }, shared: i === 1 && hostCore.indoorShared(s) }
    const r = frames[i].getBoundingClientRect()
    return { ss: s, rect: [r.left, r.top, r.width, r.height], cam: { ...cam, controls: buttonsOf([apis[i]], r.width), talkBoxes: boxesOf([apis[i]], r.left, r.width) } }
  })
  // Keep the region during battles and result screens, so returning does not re-enter with a blank
  // frame and a fade. Lobby, partner choice and disconnects release it.
  const keep = ss.filter((s, i) => s && !seats[i] && !['lobby', 'pick'].includes(s.state.scene.kind)).map(s => s.me)
  let views = null
  try {
    views = hostCore.render(seats, keep)
    hosting.drew()
  } catch (e) {
    hosting.missed(e)
    views = [null, null]
  }
  // This page has only the camera button over the picture; the seats see to their own panels.
  letThrough(views.flatMap((v, i) => (v ? inPixels(v.standing, seats[i].rect?.[2] ?? innerWidth).map(([l, t, r, b]) => [l + (seats[i].rect?.[0] || 0), t, r + (seats[i].rect?.[0] || 0), b]) : [])), performance.now())
  apis.forEach((x, i) => x && guard(() => {
    x.view(views[i])
    // Seats the host does not draw render themselves, with only labels as in the split view.
    x.camera(views[i] ? null : { tags })
  }))
}
requestAnimationFrame(frame)
