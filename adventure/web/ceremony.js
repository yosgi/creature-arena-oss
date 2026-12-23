// Growth list after a battle, and the evolution ceremony. The logic (bar segments, lines, pending
// evolutions) does not touch the DOM and is tested by ceremony_test.mjs. The ceremony is purely
// local: the server has already stored the result, so nothing is sent and nobody else has to wait.
import { tr } from './i18n.js'

// Segments of the experience bar. bar = [xp, level start, level end] before, then the same after
// (see journey.growth_row). Without a level-up: one segment. With one: fill up, then start from 0.
// At the level cap, where the end is null, the bar stays full.
export function barSegments(bar, levelled) {
  const [x0, f0, n0, x1, f1, n1] = bar
  const part = (x, f, n) => (n == null || n <= f ? 1 : Math.max(0, Math.min(1, (x - f) / (n - f))))
  const from = part(x0, f0, n0), to = part(x1, f1, n1)
  if (!levelled) return [{ from, to }]
  return [{ from, to: 1 }, { from: 0, to }]
}

// Lines shown for one creature, in order. name(key) turns a form key into a display name.
export function rowLines(row, name) {
  const who = name(row.old)
  const lines = []
  if (row.gained > 0) lines.push(row.fought
    ? tr('{who} 获得了 {gained} 点经验', { who, gained: row.gained })
    : tr('{who} 跟队获得了 {gained} 点经验', { who, gained: row.gained }))
  else if (row.capped) lines.push(tr('{who} 已到等级上限，没有获得经验', { who }))
  if (row.levelled) lines.push(tr('{who} 升到了 Lv.{level}！', { who, level: row.level }))
  if (row.evolved) lines.push(tr('咦？{who} 的样子……', { who }))
  return lines
}

// Evolutions in this result whose ceremony has not been shown. seen holds result ids, so reconnects
// and redraws do not replay them.
export function pendingEvolutions(result, seen) {
  if (!result?.id || seen.has(result.id)) return []
  return (result.growth || []).filter(r => r.evolved)
}

// Seen result ids live in sessionStorage, so a page reload does not replay them either.
export function seenStore(storage, key = 'prologue.ceremonies') {
  let ids = []
  try { ids = JSON.parse(storage?.getItem(key) || '[]') } catch { ids = [] }
  const set = new Set(Array.isArray(ids) ? ids : [])
  return {
    has: id => set.has(id),
    add(id) {
      set.add(id)
      try { storage?.setItem(key, JSON.stringify([...set].slice(-40))) } catch { /* not being able to write (private mode) is fine */ }
    },
  }
}

// Interval between alternating silhouettes, slow to fast, for progress t in 0-1.
export function swapInterval(t) {
  return Math.round(420 - 370 * Math.min(1, Math.max(0, t)) ** 1.6)
}

// ---- Ceremony (DOM) ----
let current = null

export function active() {
  return !!current
}
// Confirm keys of keyboard and controller: the first press reveals, the next one closes.
export function confirm() {
  current?.confirm()
}

// Play each evolution in turn. opts: { name, paint(canvas, key), load(keys) => Promise, beep(cue),
// reduced }
export async function playAll(rows, opts) {
  for (const row of rows) await play(row, opts)
}

export function play(row, { name, paint, load, beep, reduced }) {
  return new Promise(resolve => {
    const oldName = name(row.old), newName = name(row.form)
    const root = document.createElement('div')
    root.id = 'evoCeremony'
    root.className = reduced ? 'gentle' : ''
    root.setAttribute('role', 'dialog')
    root.setAttribute('aria-modal', 'true')
    root.setAttribute('aria-label', tr('进化'))
    root.innerHTML =
      '<div class="evoStage"><div class="evoGlow"></div><div class="evoSprites"><canvas class="evoOld" width="48" height="48"></canvas><canvas class="evoNew" width="48" height="48"></canvas></div><div class="evoBurst" aria-hidden="true"></div></div><p class="evoText" aria-live="polite"></p><button class="gold evoOk" hidden>' +
        tr('继续') + '</button>'
    document.body.appendChild(root)
    const $ = s => root.querySelector(s)
    const text = $('.evoText'), button = $('.evoOk')
    const oldCanvas = $('.evoOld'), newCanvas = $('.evoNew')
    const timers = []
    let swap = 0, revealed = false, closed = false
    const later = (fn, ms) => timers.push(setTimeout(fn, ms))
    const draw = () => { paint(oldCanvas, row.old); paint(newCanvas, row.form) }
    draw()
    Promise.resolve(load?.([row.old, row.form])).then(draw, () => {})
    text.textContent = tr('咦？{oldName} 的样子……', { oldName })
    requestAnimationFrame(() => root.classList.add('open'))
    beep('notice')

    function alternate(start, total) {
      // Old and new silhouettes alternate faster and faster.
      const tick = () => {
        if (revealed || closed) return
        const t = (performance.now() - start) / total
        if (t >= 1) return
        swap ^= 1
        root.classList.toggle('showNew', !!swap)
        timers.push(setTimeout(tick, swapInterval(t)))
      }
      tick()
    }
    function reveal() {
      if (revealed) return
      revealed = true
      for (const id of timers) clearTimeout(id)
      root.classList.remove('pulse', 'morph')
      root.classList.add('showNew', 'reveal')
      if (!reduced) {
        const burst = $('.evoBurst')
        burst.innerHTML = Array.from({ length: 18 }, (_, i) =>
          '<i style="--a:' + (i * 20) + 'deg;--d:' + (70 + (i % 3) * 26) + 'px"></i>').join('')
      }
      beep('evolveFanfare')
      text.textContent = tr('恭喜！{oldName} 进化成了 {newName}！', { oldName, newName })
      button.hidden = false
      // Accept "continue" only a moment after the reveal, against double presses.
      button.disabled = true
      timers.push(setTimeout(() => { button.disabled = false; button.focus({ preventScroll: true }) }, 450))
    }
    function close() {
      if (closed) return
      closed = true
      for (const id of timers) clearTimeout(id)
      root.classList.remove('open')
      setTimeout(() => root.remove(), reduced ? 0 : 220)
      current = null
      resolve()
    }
    current = {
      confirm() {
        if (!revealed) reveal()
        else if (!button.disabled) close()
      },
    }
    button.onclick = () => { beep('confirm'); close() }

    if (reduced) {
      // Gentle version: no flash or alternation, just a slow fade to the new form.
      later(() => root.classList.add('morph'), 900)
      later(reveal, 2600)
      return
    }
    later(() => { root.classList.add('pulse'); beep('evolveRise') }, 700)
    later(() => { root.classList.add('morph'); alternate(performance.now(), 3200) }, 1500)
    later(() => root.classList.add('flash'), 4700)
    later(reveal, 4900)
  })
}
