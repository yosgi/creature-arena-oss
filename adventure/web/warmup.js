// Warms up the battle engine. The last step of starting Godot (callMain) blocks the main thread for
// two or three seconds and cannot yield. Downloading and compiling do not block, so they run
// quietly first, and the last step runs when the player will not notice:
// - Locally (Mac app, local server) a loading screen covers everything on entering the adventure,
//   and nothing stalls afterwards.
// - Online, tens of MB take long and must not hold the player up. After the download it waits until
//   the player has been idle for 1.5 s, at most 20 s, or starts at once when a battle begins. The same
//   screen covers only the first arrival there, until the place can be seen; it never waits for the engine.
//
// The loading animation uses only transform / opacity, which the compositor runs while the main
// thread is blocked (as in battle_intro.js).
import { tr } from './i18n.js'

// giveUp and longest are generous on purpose. A busy computer needs 4 s for the files and 7 s for each
// start, and without the cover the same start would freeze the game in the player's hands.
export const TIMING = { paint: 350, giveUp: 12000, longest: 25000, idle: 1500, patience: 20000 }

/* What to do now (pure, tested by test_warmup.py with node). s: { phase:'files' 'boot', covered,
   held, loaded, failed, fighting, since, heldFor, idleFor }, times in ms. Returns { boot, uncover,
   done }. */
export function nextStep(s, T = TIMING) {
  if (s.loaded || s.failed) return { boot: false, uncover: s.covered, done: true }
  // A battle has begun: its intro covers the screen, and game.js handles the rest of the loading.
  if (s.fighting) return { boot: s.phase === 'files', uncover: s.covered, done: true }
  if (s.covered) {
    // Take the main thread only after the cover has been painted. If the files are late, let the
    // player in and continue as online, when idle.
    if (s.phase === 'files' && s.held && s.since >= T.paint) return { boot: true, uncover: false, done: false }
    return { boot: false, uncover: s.since >= (s.phase === 'files' ? T.giveUp : T.longest), done: false }
  }
  return { boot: s.phase === 'files' && s.held && (s.idleFor >= T.idle || s.heldFor >= T.patience), uncover: false, done: false }
}
// Whether the screen over the first arrival online goes away: once the place can be seen, in a battle, or
// when it takes too long.
export const lifts = ({ shown, fighting, since }, T = TIMING) => fighting || shown && since >= T.paint || since >= T.giveUp
export const isLocal = host => host === 'localhost' || host === '127.0.0.1' || host === '[::1]'

// A 16x16 ball, shown enlarged.
function ball() {
  const c = document.createElement('canvas'), g = c.getContext('2d')
  c.width = c.height = 16
  for (let y = 0; y < 16; y++) for (let x = 0; x < 16; x++) {
    const dx = x - 7.5, dy = y - 7.5, d = Math.hypot(dx, dy)
    if (d > 7.9) continue
    const button = Math.hypot(dx, dy)
    g.fillStyle = d > 6.9 ? '#1b2733' : button < 1.6 ? '#fffdf2' : button < 2.9 ? '#1b2733' : Math.abs(dy) < 1 ? '#1b2733'
      : dy < 0 ? (dx + dy < -7 ? '#ff9d8c' : dx > 3.4 ? '#b8322f' : '#e14b41') : (dx > 3.4 ? '#c9cdbd' : '#f6f1de')
    g.fillRect(x, y, 1, 1)
  }
  return c
}
function curtain(reduced) {
  const el = document.createElement('div')
  el.id = 'warmup'
  el.setAttribute('role', 'status')
  el.style.cssText = 'position:fixed;inset:0;z-index:99;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:22px;' +
    'background:radial-gradient(circle at 50% 42%,#2b5a63,#10272c 70%);color:#fff2cf;font:600 20px/1.4 system-ui,"PingFang SC",sans-serif;letter-spacing:.08em;cursor:progress'
  const c = ball(), text = document.createElement('div'), dots = document.createElement('div')
  c.style.cssText = 'width:112px;height:112px;image-rendering:pixelated;transform-origin:50% 92%'
  text.textContent = tr('正在收拾背包，准备出发')
  dots.style.cssText = 'display:flex;gap:10px'
  dots.setAttribute('aria-hidden', 'true')
  for (let i = 0; i < 3; i++) dots.appendChild(document.createElement('i')).style.cssText = 'width:9px;height:9px;border-radius:2px;background:#f4c95d'
  el.append(c, text, dots)
  document.body.appendChild(el)
  if (!reduced) {
    const turn = d => ({ transform: 'rotate(' + d + 'deg)' })
    c.animate([turn(0), { ...turn(-20), offset: .12 }, { ...turn(16), offset: .28 }, { ...turn(-9), offset: .42 }, { ...turn(0), offset: .54 }, turn(0)],
      { duration: 1300, iterations: Infinity, easing: 'ease-in-out' })
    ;[...dots.children].forEach((d, i) => d.animate([{ opacity: .25 }, { opacity: 1, offset: .3 }, { opacity: .25, offset: .7 }, { opacity: .25 }],
      { duration: 1200, delay: i * 200 - 1200, iterations: Infinity }))
    el.animate([{ opacity: 0 }, { opacity: 1 }], { duration: 160 })
  }
  return el
}

/* One engine for createWarmup out of the two couch seats' (list() looks them up each time, null
   while a page is missing). Both download at once, but the second starts only after the first has
   finished, so it counts as held as soon as the first does and go releases both. In a battle only
   what that seat waits for starts now; the other stays held until its own first battle. */
export function pairWarmup(list) {
  const all = () => list().filter(Boolean)
  const ended = e => e.loaded() || e.failed()
  return {
    open: () => all().forEach(e => e.open()),
    held: () => all().some(e => e.held()),
    go() {
      const [first, second] = list(), free = !first?.fighting()
      first?.go()
      if (second && (free || second.fighting())) second.go()
    },
    loaded: () => { const l = all(); return l.length === 2 && l.every(ended) && l.some(e => e.loaded()) },
    failed: () => { const l = all(); return l.length > 0 && l.every(e => e.failed()) },
    fighting: () => all().some(e => e.fighting()),
  }
}

/* createWarmup(engine, { local }) engine: { open(), held(), go(), loaded(), failed(), fighting() }.
   open downloads and compiles but stops before the last step, go releases it. begin() is called on
   entering the adventure, repeats are harmless; touch() on player input; arrive(shown) with the first
   place online, shown() telling whether it can be seen yet. While covered is true,
   callers must not pass keys or controllers to the game. */
export function createWarmup(engine, { local = isLocal(location.hostname), longest = TIMING.longest } = {}) {
  let phase = '', el = null, timer = 0, began = 0, heldAt = 0, touched = 0, arrived = false, arriving = 0
  const reduced = matchMedia('(prefers-reduced-motion: reduce)').matches
  // While covered, key presses must not reach the page below. Releases pass, or direction keys
  // would stay held. System and browser shortcuts with Cmd / Ctrl / Alt pass too.
  addEventListener('keydown', e => {
    touched = performance.now()
    if (!el || e.metaKey || e.ctrlKey || e.altKey) return
    e.stopImmediatePropagation()
    e.preventDefault()
  }, true)
  addEventListener('pointerdown', () => { touched = performance.now() }, true)
  function uncover() {
    const old = el
    el = null
    if (!old) return
    old.style.pointerEvents = 'none'
    if (reduced) return old.remove()
    old.animate([{ opacity: 1 }, { opacity: 0 }], { duration: 240, fill: 'forwards' })
    setTimeout(() => old.remove(), 260)
  }
  function tick() {
    if (arriving) return // the engine would hold up the picture everybody waits for
    const now = performance.now(), held = engine.held()
    if (held && !heldAt) heldAt = now
    const step = nextStep({ phase, covered: !!el, held, loaded: engine.loaded(), failed: engine.failed(), fighting: engine.fighting(),
      since: now - began, heldFor: heldAt ? now - heldAt : 0, idleFor: now - touched }, { ...TIMING, longest })
    if (step.uncover) uncover()
    if (step.boot) { phase = 'boot'; engine.go() }
    if (step.done) { phase = 'done'; clearInterval(timer) }
  }
  return {
    get covered() { return !!el },
    get started() { return !!phase },
    touch() { touched = performance.now() },
    arrive(shown) {
      if (arrived) return
      arrived = true
      if (local || el || engine.fighting()) return
      const from = performance.now()
      el = curtain(reduced)
      arriving = setInterval(() => {
        const now = performance.now()
        if (!lifts({ shown: shown(), fighting: engine.fighting(), since: now - from })) return
        clearInterval(arriving)
        arriving = 0
        touched = now
        uncover()
      }, 50)
    },
    begin() {
      if (phase) return
      phase = 'files'
      began = touched = performance.now()
      if (local && !engine.loaded() && !engine.fighting()) el = curtain(reduced)
      // Start the timer before the download: if open throws, the cover still goes away in time
      // instead of blocking keys for good.
      timer = setInterval(tick, 50)
      engine.open()
    },
  }
}
