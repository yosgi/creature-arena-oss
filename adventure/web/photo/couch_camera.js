// The camera of the couch page: one picture of both players' screens as they lie on the TV.
import { createCamera, PAD_KEY } from './camera.js'
import { pageLayers, arenaLayer, pageTalk } from './compose.js'

// frames: both seat iframes; api(i): a seat's couchApi; shells: the arena shells of host mode, or
// null; swapped(): whether the halves of a merged view are swapped.
export function createCouchCamera({ pads = () => false, frames, api, shells, sound }) {
  const pages = () => [0, 1].map(i => { try { return api(i)?.photo?.() || null } catch { return null } })
  function look() {
    const seen = pages()
    if (!seen.some(Boolean)) return null
    const w = innerWidth, h = innerHeight, layers = pageLayers(document), talks = []
    const merged = document.body.className === 'merged', shared = document.body.className === 'shared-battle'
    frames.forEach((frame, i) => {
      if (!seen[i]) return
      const doc = frame.contentDocument, r = frame.getBoundingClientRect()
      layers.push(...pageLayers(doc, r.left, r.top))
      const right = merged ? doc.body.dataset.half === 'right' : doc.documentElement.dataset.side === 'right'
      const talk = pageTalk(doc, { x: right ? w / 2 : 0, y: 0, w: w / 2, h })
      // While both read the same lines their own boxes are only hidden by the shared one.
      if (talk && document.getElementById('sharedTalk')?.hidden !== false) talks.push(talk)
    })
    // One battle in the middle: one backdrop behind all of it instead of a strip on each side.
    if (shared) {
      const back = layers.find(l => l.cover)
      layers.splice(0, layers.length, ...(back ? [{ ...back, x: 0, y: 0, w, h }] : []))
    }
    const both = pageTalk(document, { x: 0, y: 0, w, h })
    if (both) talks.push(both)
    const arenas = [0, 1].map(i => {
      if (shells) return shells[i].frame && arenaLayer(shells[i].el, shells[i].frame)
      const r = frames[i].getBoundingClientRect()
      return seen[i]?.arena && arenaLayer(seen[i].arena, seen[i].arena, r.left, r.top)
    }).filter(Boolean)
    layers.push(...arenas)
    const one = seen[0] || seen[1], places = [...new Set(seen.filter(Boolean).map(s => s.place))]
    if (!merged && !shared && !(seen[0] && seen[1])) {
      // The other half shows a card without a picture: take only the half with something to see.
      const r = frames[seen[0] ? 0 : 1].getBoundingClientRect(), move = l => ({ ...l, x: l.x - r.left })
      return { w: r.width, h, ratio: devicePixelRatio, layers: layers.map(move), talks: talks.map(move), split: false, place: one.place, names: one.names, at: Date.now() }
    }
    return { w, h, ratio: devicePixelRatio, layers, talks, split: !merged && !shared, place: places.join(' / '), names: one.names, at: Date.now() }
  }
  // Only the page on the left can cover the button, with a menu, a result or an evolution.
  const covered = () => frames.some((frame, i) => {
    const doc = frame.contentDocument, half = doc?.body?.dataset.half
    return (half ? half === 'left' : i === 0) && (!!frame.contentWindow?.couchApi?.windows().length || !!doc?.querySelector('.talk-over'))
  })
  return createCamera({ covered, parent: document.body, ready: () => pages().some(Boolean), look, sound, keys: () => pads() ? PAD_KEY : '1 · 0' })
}
