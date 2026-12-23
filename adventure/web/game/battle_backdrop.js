// Pictures of the field taken when a battle starts: for the intro, and blurred for the sides of
// the arena.
import { couchSeat, couchHost, $, reducedMotion } from './page.js'
import { state, localSharedFight } from './session.js'
import { hosted } from './host_view.js'

// The arena is portrait and leaves the sides of wide screens empty: fill them with the field at the
// moment the battle starts, shrunk and enlarged again, which blurs it without a filter every frame.
export function battleBackdrop() {
  const game = $('game'), old = game.querySelector('#battleBackdrop'), id = String(state.fight?.id ?? '')
  if (localSharedFight()) return old?.remove()
  // Redrawn during the same battle (new rev, reconnect) when the field canvas is already cleared:
  // keep the picture.
  if (old && id && old.dataset.fight === id) return
  const shot = fieldShot(true)
  // If the picture is empty keep the previous one.
  if (!shot || !shot.getContext('2d').getImageData(shot.width >> 1, shot.height >> 1, 1, 1).data[3]) return
  old?.remove()
  const box = document.createElement('canvas'), small = document.createElement('canvas')
  box.id = 'battleBackdrop'; box.dataset.fight = id
  small.width = 40; small.height = Math.max(1, Math.round(40 * shot.height / shot.width))
  box.width = 320; box.height = small.height * 8
  const s = small.getContext('2d'), c = box.getContext('2d')
  s.imageSmoothingQuality = c.imageSmoothingQuality = 'high'
  // Shrinking in one step would skip most pixels and sparkle; use two.
  c.drawImage(shot, 0, 0, box.width, box.height)
  s.drawImage(box, 0, 0, small.width, small.height)
  // Doubling step by step is softer than enlarging at once and shows no blocks.
  c.drawImage(small, 0, 0, box.width, box.height)  // blurred edges are translucent; do not leave the sharp original below
  let from = small
  for (let n = 2; n <= 8; n *= 2) {
    const step = n === 8 ? box : document.createElement('canvas')
    if (n < 8) { step.width = small.width * n; step.height = small.height * n }
    const g = step.getContext('2d')
    g.imageSmoothingQuality = 'high'
    g.filter = 'blur(' + n / 2 + 'px)'  // old WebKit has no filter; without it the picture is only less blurred
    g.drawImage(from, 0, 0, step.width, step.height)
    g.filter = 'none'
    from = step
  }
  // Darker towards the middle, to keep the eyes on the arena.
  const shade = c.createRadialGradient(box.width / 2, box.height / 2, box.height * .3, box.width / 2, box.height / 2, box.width * .56)
  shade.addColorStop(0, '#0e2229f2'); shade.addColorStop(1, '#0e222999')
  c.fillStyle = shade
  c.fillRect(0, 0, box.width, box.height)
  game.insertBefore(box, $('world').nextSibling)
}
// The field at that moment: this seat's part of the host canvas if the host draws, otherwise this
// page's canvas.
export function fieldShot(still) {
  if (!still && reducedMotion()) return null
  if (hosted) return couchHost()?.snapshot?.(couchSeat) || null
  const src = $('world')
  if (!src?.width) return null
  const out = document.createElement('canvas')
  out.width = src.width; out.height = src.height
  out.getContext('2d').drawImage(src, 0, 0)
  return out
}
