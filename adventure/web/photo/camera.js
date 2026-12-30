// The camera: a small button at the left edge, one key, and what happens when it is pressed. The
// page only puts the picture together (compose.js); encoding runs in a worker.
import { tr } from '../i18n.js'
import { compose, thumbSize } from './compose.js'
import { store, reason } from './store.js'

const AGAIN = 700 // ms between two pictures
const ICON = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 8.5A1.5 1.5 0 0 1 4.5 7H7l1.6-2.6h6.8L17 7h2.5A1.5 1.5 0 0 1 21 8.5v9a1.5 1.5 0 0 1-1.5 1.5h-15A1.5 1.5 0 0 1 3 17.5Z" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"/><circle cx="12" cy="12.8" r="3.6" fill="none" stroke="currentColor" stroke-width="2"/></svg>'
const still = () => matchMedia('(prefers-reduced-motion: reduce)').matches

let worker = null, asked = 0
const waiting = new Map()
function encode(bitmap) {
  if (!worker) {
    worker = new Worker(new URL('./encode_worker.js', import.meta.url))
    worker.onmessage = ({ data }) => { waiting.get(data.id)?.(data); waiting.delete(data.id) }
    worker.onerror = () => { for (const done of waiting.values()) done({ error: 'worker' }); waiting.clear(); worker = null }
  }
  return new Promise(resolve => {
    const id = ++asked
    waiting.set(id, resolve)
    worker.postMessage({ id, bitmap, thumb: thumbSize(bitmap.width, bitmap.height) }, [bitmap])
  })
}
// Older WebKit without OffscreenCanvas: toBlob, which encodes in the background too.
async function encodeHere(canvas) {
  const { w, h } = thumbSize(canvas.width, canvas.height), small = plain(w, h)
  small.getContext('2d').drawImage(canvas, 0, 0, small.width, small.height)
  const blob = (from, quality) => new Promise((resolve, reject) => from.toBlob(b => (b ? resolve(b) : reject(Error('empty'))), 'image/jpeg', quality))
  const [photo, thumb] = await Promise.all([blob(canvas, .92), blob(small, .8)])
  return { photo, thumb, small }
}
const offscreen = () => typeof OffscreenCanvas === 'function' && typeof Worker === 'function' && !!OffscreenCanvas.prototype.transferToImageBitmap
const plain = (w, h) => Object.assign(document.createElement('canvas'), { width: w, height: h })

// The two-window mark on the controller's own button (View, Share or Back).
export const PAD_KEY = '⧉'

// parent: element that gets the button. ready(): whether there is something to photograph.
// look(): what is on screen now (see compose). sound(): the shutter. keys(): label of the key,
// which changes when a controller is picked up.
// covered(): whether a menu lies over the button; the key still takes pictures then.
export function createCamera({ parent, ready, look, sound, keys, covered = () => false }) {
  const button = document.createElement('button')
  button.id = 'photoButton'
  button.type = 'button'
  button.tabIndex = -1
  button.hidden = true
  button.innerHTML = ICON + '<kbd></kbd>'
  const cap = button.lastChild
  button.setAttribute('aria-label', tr('拍照'))
  // The focus stays where it is, or held keys of both players would be dropped.
  button.addEventListener('pointerdown', e => e.preventDefault())
  button.onclick = () => take()
  const note = document.createElement('div')
  note.id = 'photoNote'
  note.setAttribute('role', 'status')
  note.hidden = true
  parent.append(button, note)
  const lit = new Set() // the light and the picture on the screen now
  let stage = 0 // goes up with every battle: what a picture from before it would still show is left out
  let last = -AGAIN, busy = false, told = false, noteTimer = 0, warmed = false
  let flying = 0, due = null // pictures on their way to the button, and what is to be read once they are there
  // A battle begins: nothing of a picture taken just before lies over it. It is saved all the same. That one could not be
  // kept is still to be said: it comes once there is room for it.
  function clear() {
    stage++
    lit.forEach(el => el.remove())
    lit.clear()
    flying = 0
    clearTimeout(noteTimer)
    if (due?.saved) due = null
    note.hidden = true
  }
  // Called with every state too: at the start of a battle the button goes at once, and after it it is back.
  function refresh() {
    const off = !ready()
    if (off && !button.hidden) clear()
    if (button.hidden !== off) button.hidden = off
    if (!off && due && note.hidden && !flying) say(due.text, due.saved)
    return off
  }
  setInterval(() => {
    const off = refresh()
    button.classList.toggle('covered', !off && covered())
    const key = keys()
    if (cap.textContent !== key) {
      cap.textContent = key
      button.title = tr('拍照') + ' · ' + key
    }
    if (!off && !warmed) { warmed = true; setTimeout(warm, 2500) }
  }, 400)
  // The first picture would pay for starting the worker, the canvas and the font: do that early.
  async function warm() {
    if (busy || !offscreen()) return
    const talk = { x: 0, y: 0, w: innerWidth, h: innerHeight, speaker: 'A', text: 'A' }
    const canvas = compose({ w: innerWidth, h: innerHeight, ratio: devicePixelRatio, layers: [], talks: [talk], place: 'A', names: ['A'], at: 0 }, (w, h) => new OffscreenCanvas(w, h))
    ;(await encode(canvas.transferToImageBitmap())).small?.close()
  }

  // The picture flies over the place of the note: nothing is said before it has landed, and what stands there when the
  // next one starts comes back after it. saved: this is the one line that is told once. It never takes the place of a
  // picture that could not be kept, or they would believe that all of them were; it is told after a later one.
  function say(text, saved = false) {
    if (saved && due && !due.saved) return
    clearTimeout(noteTimer)
    due = { text, saved }
    const waits = !!flying || !ready()
    note.hidden = waits
    if (waits) return
    if (saved) told = true
    note.textContent = text
    noteTimer = setTimeout(() => { note.hidden = true; due = null }, 2600)
  }
  function flash() {
    const el = document.createElement('div')
    el.className = 'photoFlash'
    parent.append(el)
    lit.add(el)
    el.animate([{ opacity: still() ? .25 : .8 }, { opacity: 0 }], { duration: 260, easing: 'ease-out' }).finished.finally(() => { el.remove(); lit.delete(el) })
  }
  function fly(small) {
    const el = plain(small.width, small.height), to = button.getBoundingClientRect()
    el.getContext('2d').drawImage(small, 0, 0)
    small.close?.()
    el.className = 'photoFly'
    parent.append(el)
    lit.add(el)
    flying++
    clearTimeout(noteTimer)
    note.hidden = true
    const r = el.getBoundingClientRect(), x = to.left + to.width / 2 - r.left - r.width / 2, y = to.top + to.height / 2 - r.top - r.height / 2
    const frames = still() ? [{ opacity: 1 }, { opacity: 1, offset: .8 }, { opacity: 0 }]
      : [{ transform: 'scale(1.1) rotate(-2deg)', opacity: 0 }, { transform: 'scale(1) rotate(-2deg)', opacity: 1, offset: .16 },
        { transform: 'scale(1) rotate(-2deg)', opacity: 1, offset: .6, easing: 'cubic-bezier(.6,0,.8,.4)' }, { transform: 'translate(' + x + 'px,' + y + 'px) scale(.12) rotate(8deg)', opacity: .3 }]
    el.animate(frames, { duration: 1150 }).finished.finally(() => {
      el.remove()
      if (!lit.delete(el)) return
      if (!--flying && due) say(due.text, due.saved)
      if (!still()) button.animate([{ transform: 'scale(1)' }, { transform: 'scale(1.18)' }, { transform: 'scale(1)' }], { duration: 220 })
    })
  }
  async function shoot() {
    const from = performance.now(), shot = look()
    if (!shot) return null
    const fast = offscreen(), canvas = compose(shot, fast ? (w, h) => new OffscreenCanvas(w, h) : plain)
    const bitmap = fast && canvas.transferToImageBitmap()
    performance.measure('photo', { start: from, end: performance.now() })
    const done = bitmap ? await encode(bitmap) : await encodeHere(canvas)
    if (done.error) throw Error(done.error)
    return { ...done, shot }
  }
  async function take() {
    const now = performance.now()
    if (busy || now - last < AGAIN || !ready()) return false
    last = now
    busy = true
    refresh() // from here on the button going means that a battle began
    const at = stage
    try {
      const job = shoot()
      requestAnimationFrame(() => { sound(); if (at === stage) flash() })
      const got = await job
      if (!got) return false
      if (at === stage) fly(got.small)
      else got.small.close?.()
      await (await store()).save({ place: got.shot.place, names: got.shot.names }, got.thumb, got.photo)
      if (!told && at === stage) say(tr('存进相册了，标题页可以看。'), true)
      return true
    } catch (e) {
      console.error('photo', e)
      say(reason(e))
      return false
    } finally {
      busy = false
    }
  }
  return { take, button, refresh, clear }
}
