// Panels in the corners let a trainer through who stands behind them: at the edge of a map the camera
// cannot go further, so the minimap and the buttons above the trainer turn to glass until they are past.
const EVERY = 250 // ms between two measurements of the panels
const AWAY = 8 // px beyond the panel before it comes back
const STAY = 350 // ms
const hits = (a, b, room = 0) => a[0] < b[2] + room && a[2] > b[0] - room && a[1] < b[3] + room && a[3] > b[1] - room

// groups: [[selector of the panel that fades as one, selector of what is to be seen of it]].
// Returns (bodies, now) => void, called every frame; bodies: rectangles in pixels of this page.
export function createSeeThrough(groups, find = s => [...document.querySelectorAll(s)]) {
  const kept = groups.map(([panel, parts]) => ({ panel, parts, at: -1e9, rects: [], last: -1e9, on: false }))
  const show = g => { for (const el of find(g.panel)) el.classList.toggle('seeThrough', g.on) }
  return (bodies, now) => {
    for (const g of kept) {
      if (now - g.at >= EVERY && (bodies.length || g.on)) {
        g.at = now
        g.rects = find(g.parts).filter(el => !el.closest('[hidden]')).map(el => el.getBoundingClientRect()).filter(r => r.width && r.height).map(r => [r.left, r.top, r.right, r.bottom])
        if (g.on) show(g) // the page may have built the panel anew
      }
      if (bodies.some(b => g.rects.some(r => hits(b, r, g.on ? AWAY : -2)))) g.last = now
      const on = now - g.last < STAY
      if (on === g.on) continue
      g.on = on
      show(g)
    }
  }
}
export const inPixels = (rects, width) => (rects || []).filter(Boolean).map(r => r.map(v => v * width))
