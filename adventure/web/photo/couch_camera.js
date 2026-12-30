// The camera of the couch page: one picture of both players' screens as they lie on the TV.
import { createCamera, PAD_KEY } from './camera.js'
import { pageLayers, pageTalk } from './compose.js'

// frames: both seat iframes; api(i): a seat's couchApi. A battle is never in it: whoever fights
// takes none, and while only one fights the other one gets a picture of their own half.
export function createCouchCamera({ pads = () => false, frames, api, sound }) {
  const pages = () => [0, 1].map(i => { try { return api(i)?.photo?.() || null } catch { return null } })
  function look() {
    const seen = pages()
    if (!seen.some(Boolean)) return null
    const w = innerWidth, h = innerHeight, layers = pageLayers(document), talks = []
    const merged = document.body.className === 'merged'
    frames.forEach((frame, i) => {
      if (!seen[i]) return
      const doc = frame.contentDocument, r = frame.getBoundingClientRect()
      layers.push(...pageLayers(doc, r.left, r.top))
      const right = merged ? doc.body.dataset.half === 'right' : doc.documentElement.dataset.side === 'right'
      const talk = pageTalk(doc, { x: right ? w / 2 : 0, y: 0, w: w / 2, h })
      // While both read the same lines their own boxes are only hidden by the shared one.
      if (talk && document.getElementById('sharedTalk')?.hidden !== false) talks.push(talk)
    })
    const both = pageTalk(document, { x: 0, y: 0, w, h })
    if (both) talks.push(both)
    const one = seen[0] || seen[1], places = [...new Set(seen.filter(Boolean).map(s => s.place))]
    if (!merged && !(seen[0] && seen[1])) {
      // The other half shows a battle or a card: take only the half with something to see.
      const r = frames[seen[0] ? 0 : 1].getBoundingClientRect(), move = l => ({ ...l, x: l.x - r.left })
      return { w: r.width, h, ratio: devicePixelRatio, layers: layers.map(move), talks: talks.map(move), split: false, place: one.place, names: one.names, at: Date.now() }
    }
    return { w, h, ratio: devicePixelRatio, layers, talks, split: !merged, place: places.join(' / '), names: one.names, at: Date.now() }
  }
  const fights = i => { try { return !!api(i)?.inBattle?.() } catch { return false } }
  // Only the page below the button can cover it, with a menu, a result or an evolution: the left one, or the right one
  // while the left one fights (css/photo.css).
  const under = () => document.body.dataset.splitBattle === 'left' ? 'right' : 'left'
  const covered = () => frames.some((frame, i) => {
    const doc = frame.contentDocument, half = doc?.body?.dataset.half
    return (half || (i ? 'right' : 'left')) === under() && (!!frame.contentWindow?.couchApi?.windows().length || !!doc?.querySelector('.talk-over'))
  })
  return createCamera({ covered, parent: document.body, ready: () => pages().some(Boolean), look, sound, keys: () => pads() ? PAD_KEY : ['1', '0'].filter((key, i) => !fights(i)).join(' · ') })
}
