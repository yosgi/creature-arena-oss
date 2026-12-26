// The people of Starfall Lake and the things of its story (server/stories/lake_folk.py, lake_stage.py):
// rods, bucket, lamp, the mooring posts with their knots, the net and the two men in black.
// The creatures themselves are drawn by life.js, like everywhere else.
const T = 24, px = v => v * T + 12
const clamp = (v, a = 0, b = 1) => Math.max(a, Math.min(b, v))
const PEOPLE = new Set(['lake_bobber', 'lake_sinker', 'lake_sedge', 'lake_dipper'])
export const owns = spot => PEOPLE.has(spot.id) || /^lake_knot\d$/.test(spot.id)

// The clock of the server, going on between two messages.
let mark = { now: null, t: 0 }
export function clock(lake, t) {
  if (mark.now !== lake.now) mark = { now: lake.now, t }
  return lake.now + clamp(t - mark.t, 0, 1)
}

// Where somebody is on a way of corners after so many seconds: [x, y, face, still walking].
export function along(way, seconds, speed) {
  let left = Math.max(0, seconds) * speed
  for (let n = 1; n < way.length; n++) {
    const [a, b] = way[n - 1], [u, v] = way[n], far = Math.hypot(u - a, v - b)
    const face = (Math.round(Math.atan2(a - u, v - b) * 4 / Math.PI) + 8) % 8
    if (left < far) return [a + (u - a) * left / far, b + (v - b) * left / far, face, true]
    left -= far
    if (n === way.length - 1) return [u, v, face, false]
  }
  return [...way[0], 0, false]
}

function rod(art, x, y, side, t, float) {
  const tip = [x + side * 6, y - 34], sink = y + side * 0 + (side > 0 ? 26 : -30) + Math.sin(t * 1.3 + x) * 1.2
  art.line(x + side * 5, y - 12, ...tip, '#7a5634', 1.6)
  art.line(...tip, x + side * 9, sink, '#e8eef2a0', .7)
  art.oval(x + side * 9, sink, 2.2, 1.6, float)
  art.rect(x + side * 9 - 1, sink - 3, 2, 2, '#fff6e2')
}
function bucket(art, x, y, stars, t) {
  art.rect(x - 5, y - 9, 10, 9, '#6b5038')
  art.rect(x - 5, y - 7, 10, 1, '#a88458')
  art.oval(x, y - 9, 5, 1.8, stars ? '#26366c' : '#8fb4c4')
  if (stars) for (let k = 0; k < 3; k++) if (Math.sin(t * 2 + k * 2.1) > -.4) art.rect(x - 3 + k * 2.4, y - 10 + k % 2, 1, 1, '#ffe89a')
}
const DOING = {
  fish(art, s, x, y, t) { s.id === 'lake_bobber' ? rod(art, x, y, -1, t, '#e0503c') : rod(art, x, y, 1, t, '#5a7a8a'); bucket(art, x + (s.id === 'lake_bobber' ? 13 : -13), y + 1, false, t) },
  cut(art, s, x, y) { for (let k = 0; k < 4; k++) art.line(x + 12 + k * 2, y + 1, x + 9 + k * 3, y - 15 - k % 2 * 3, k % 2 ? '#b9a85a' : '#8f9a48', 1.4) },
  mat(art, s, x, y) { art.rect(x - 26, y - 3, 17, 5, '#a8904e'); for (let k = 0; k < 4; k++) art.rect(x - 26 + k * 4.4, y - 3, 1, 5, '#cdb878') },
  mend(art, s, x, y) { art.rect(x + 10, y - 3, 16, 4, '#8a6238'); art.rect(x + 10, y - 3, 16, 1, '#b98a54') },
  scoop(art, s, x, y, t) { bucket(art, x + 13, y + 1, true, t) },
  door(art, s, x, y, t) { if (s.id === 'lake_sedge') { art.rect(x + 11, y - 9, 6, 8, '#54402f'); art.rect(x + 12, y - 8, 4, 5, Math.sin(t * 5) > -.8 ? '#ffd98a' : '#ffc860') } },
}

function person(art, objects, s, t) {
  const x = s.px, y = s.py
  objects.push([y, () => {
    if (!s.moving) DOING[s.doing]?.(art, s, x, y, t)
    // Whoever dozes nods a little; whoever talks looks at the one before them.
    const nods = s.doing === 'doze' && s.heed == null ? Math.max(0, Math.sin(t * .9)) * 1.4 : 0
    art.hero(art.dressed(s.trainer, s.outfit), x, y + nods, s.moving ? s.face : s.heed ?? s.face, s.moving ? t * 8 : null, .95)
  }])
}

// The orange triangle on the corner of the net. Drawn here, for town.js does not run in the terrain worker.
function tag(art, x, y) {
  art.line(x, y - 3, x, y + 1, '#54402f', 1)
  for (let j = 0; j < 9; j++) art.rect(x - j * .62 - 1, y + j, j * 1.24 + 2, 1, j && j < 8 ? '#f08a24' : '#4a2a18')
}
function post(art, x, y, tied) {
  art.rect(x - 4, y - 21, 8, 24, '#4a3324')
  art.rect(x - 3, y - 21, 6, 22, '#9a7048')
  art.rect(x - 3, y - 21, 2, 22, '#b98a5c')
  if (tied) for (const v of [-15, -12]) { art.rect(x - 5, y + v, 10, 2, '#e6d3aa'); art.rect(x - 5, y + v + 1, 10, 1, '#a88f64') }
}

// Everything of the story that is not a creature.
export function scene({ art, c, trip, t, objects }) {
  for (const s of trip?.spots || []) if (PEOPLE.has(s.id)) person(art, objects, s, t)
  const lake = trip?.lake
  if (!lake) return
  const { cells } = lake, now = clock(lake, t), s = lake.scene
  // The net lies over her until the second knot is undone, and sags a little after the first.
  if (lake.net && !lake.net.every(Boolean)) {
    const [u, v] = cells.net.map(px), sag = lake.net.some(Boolean) ? 3 : 0
    objects.push([v + 1, () => {
      art.line(u - 23, v - 15 + sag, u + 26, v - 12 + sag, '#695043', 5)
      for (let j = -2; j <= 2; j++) {
        art.line(u - 23, v - 17 + j * 4 + sag, u + 23, v - 13 + j * 4 + sag, '#dfcba5', 1.5)
        art.line(u + j * 8 - 5, v - 28 + sag, u + j * 8 + 4, v - 5 + sag, '#dfcba5', 1.5)
      }
      tag(art, u + 21, v - 12 + sag)
    }])
  }
  if (lake.net) lake.net.forEach((loose, n) => {
    const [x, y] = cells.posts[n].map(px), [u, v] = cells.net.map(px), tie = lake.ties?.[n]
    // A rope that is being untied goes slack before it falls.
    const slack = loose ? 1 : tie?.at ? clamp((now - tie.at) / 2.2) : 0
    objects.push([y, () => {
      post(art, x, y, !loose)
      if (slack >= 1) return
      const shake = slack ? 0 : Math.sin(now * 7) * Math.max(0, Math.sin(now * .8)) * 1.3
      const mid = [(x + u) / 2, (y + v) / 2 - 12 + slack * 14 + shake]
      art.line(x, y - 13, ...mid, '#8a7450', 2)
      art.line(...mid, u + Math.sign(x - u) * 20, v - 8, '#8a7450', 2)
    }])
  })
  else if (lake.heap) for (const at of cells.posts) { const [x, y] = at.map(px); objects.push([y, () => post(art, x, y, false)]) }
  if (lake.heap) {
    const x = px(24.5), y = px(35.6)
    objects.push([y - 8, () => {
      art.oval(x, y, 21, 6, '#7d6b4a'); art.oval(x, y - 2, 18, 5, '#c9b486')
      for (let k = -3; k <= 3; k++) { art.line(x + k * 5 - 4, y - 6, x + k * 5 + 4, y + 2, '#8d7850', 1); art.line(x + k * 5 + 4, y - 6, x + k * 5 - 4, y + 2, '#e6d8b0', 1) }
    }])
  }
  const walks = s && (s.kind === 'men' || s.kind === 'off')
  if (walks || lake.men) cells.men.forEach((at, n) => {
    const [x, y, face, moving] = walks ? along(s.paths[n], now - s.at, s.kind === 'men' ? 52 : 74) : [...at.map(px), 2, false]
    objects.push([y, () => art.hero(14 + n, x, y, moving ? face : 2, moving ? t * 8 : null, .95)])
  })
}
