// The people of the street in Maple Town (server/stories/maple_folk.py): where they stand comes from the server,
// what they have with them is drawn here. Their bodies stay as they are; only the things around them move.
const INK = '#3a2c34'

function cone(art, x, y, scoop) { art.line(x, y, x, y - 5, '#d9a15c', 3); art.oval(x, y - 7, 3, 2.8, scoop); art.rect(x - 1, y - 9, 1, 1, '#fff') }
function boot(art, x, y, color) { art.rect(x, y - 9, 5, 7, INK); art.rect(x + 1, y - 8, 3, 6, color); art.rect(x, y - 3, 8, 4, INK); art.rect(x + 1, y - 3, 6, 2, color) }
function cat(art, x, y, color, t, n) {
  const flick = Math.sin(t * 1.7 + n * 2) > .7 ? 1 : 0
  art.oval(x, y - 3, 5, 3.4, INK); art.oval(x, y - 3, 4.2, 2.7, color); art.oval(x + 4, y - 6, 3.2, 2.9, INK); art.oval(x + 4, y - 6, 2.5, 2.2, color)
  for (const k of [2, 5]) art.rect(x + k, y - 10 + (k === 5 ? flick : 0), 2, 3, color); art.line(x - 4, y - 3, x - 7, y - 6 - Math.sin(t * 2 + n) * 1.5, color, 1.6)
}
function quilts(art, x, y, t, wet) {
  for (const u of [-44, 22]) { art.rect(x + u - 1, y - 30, 4, 31, INK); art.rect(x + u, y - 29, 2, 29, '#a9764a') }
  art.line(x - 43, y - 27, x + 23, y - 27, '#e8dcc0', 1.2)
  if (wet) { for (let k = 0; k < 3; k++) { art.rect(x + 11, y - 5 - k * 4, 16, 4, INK); art.rect(x + 12, y - 4 - k * 4, 14, 3, ['#c9553f', '#f0e2c0', '#5f8fa8'][k]) } return }
  for (let k = 0; k < 2; k++) {
    const u = x - 39 + k * 21, sway = Math.sin(t * 1.3 + k) * 1.6
    for (let j = 0; j < 19; j++) for (let i = 0; i < 6; i++) art.rect(Math.round(u + i * 3 + sway * j / 19), y - 27 + j, 3, 1, (i + (j / 4 | 0)) % 2 ? ['#d9694f', '#5f8fa8'][k] : '#f3e6c8')
  }
}
const DOING = {
  count(art, x, y, t) { cat(art, x - 18, y + 2, '#e8a24e', t, 0); cat(art, x + 15, y - 2, '#f2ead8', t, 1) },
  treat(art, x, y, t) { cone(art, x + 9, y - 8, '#ffb7cf'); if (Math.sin(t * .8) > 0) art.oval(x + 9, y - 3, 1, 1.4, '#ffb7cf') },
  boots(art, x, y, t) { boot(art, x - 20, y + 1, '#7a5638'); boot(art, x - 12, y + 2, '#5a6a4a'); art.line(x + 6, y - 10, x + 26, y - 20, '#8a6238', 1.6); art.line(x + 26, y - 20, x + 28, y - 1 + Math.sin(t * 1.4) * 1.2, '#dfe8ea88', 1) },
  dizzy(art, x, y, t) { for (let k = 0; k < 3; k++) { const a = t * 1.6 + k * 2.09; art.rect(Math.round(x + Math.cos(a) * 11) - 1, Math.round(y - 33 + Math.sin(a) * 3) - 1, 2, 2, '#ffe08a') } },
  moths(art, x, y, t) { for (let k = 0; k < 4; k++) { const u = x + 16 + Math.sin(t * 1.1 + k * 1.9) * 9, v = y - 30 + Math.cos(t * 1.7 + k) * 6, w = Math.sin(t * 14 + k) > 0 ? 3 : 1; art.rect(u - w, v, w * 2 + 1, 2, '#f4ead0'); art.rect(u, v, 1, 3, '#8a7a5c') } },
  medal(art, x, y, t) { art.line(x - 3, y - 14, x, y - 9, '#c8453c', 1.6); art.line(x + 3, y - 14, x, y - 9, '#c8453c', 1.6); art.oval(x, y - 7, 3, 3, '#a8663a'); art.oval(x, y - 7, 2, 2, Math.sin(t * 2) > .9 ? '#fff0c8' : '#dc9454') },
  quilt(art, x, y, t) { quilts(art, x, y, t, false) },
  fold(art, x, y, t) { quilts(art, x, y, t, true) },
}

// An umbrella over somebody's head, its point up. For the people of the street and the crowd.
export function umbrella(art, x, y, color) {
  art.line(x + 5, y - 12, x + 5, y - 38, INK, 1.4)
  for (let j = 0; j < 9; j++) { const w = Math.round(Math.sqrt(1 - ((9 - j) / 10) ** 2) * 17); art.rect(x + 5 - w - 1, y - 44 + j, w * 2 + 2, 1, INK); art.rect(x + 5 - w, y - 44 + j, w * 2, 1, color) }
  for (const k of [-10, 0, 10]) art.line(x + 5, y - 44, x + 5 + k, y - 36, '#00000022', 1)
  for (let k = -2; k <= 2; k++) art.oval(x + 5 + k * 7, y - 35, 3.6, 1.6, color)
  art.rect(x - 4, y - 42, 6, 1, '#ffffff66'); art.rect(x + 4, y - 47, 2, 4, INK)
}

export function person(art, objects, s, t, wet) {
  const x = s.px, y = s.py, open = wet && (s.moving || s.doing === 'boots')
  objects.push([y, () => {
    // The line with the quilts hangs behind its owner; everything else is beside or before them.
    const behind = s.doing === 'quilt' || s.doing === 'fold'
    if (behind && !s.moving) DOING[s.doing](art, x, y - 6, t)
    // The one who learns from the delivery robot nods now and then.
    const nod = s.doing === 'nod' && s.heed == null && t % 3.4 < .7 ? Math.round(Math.sin(t % 3.4 / .7 * Math.PI) * 2) : 0
    art.hero(art.dressed(s.trainer, s.outfit), x, y + nod, s.moving ? s.face : s.heed ?? s.face, s.moving ? t * 8 : null, .95)
    if (!behind && !s.moving) DOING[s.doing]?.(art, x, y, t)
    if (open) umbrella(art, x, y, '#e0a83c')
  }])
}

// A paper bag from the shops, hanging from the hand: beside the body from the front and the back, in
// front of the coat from the side. (x, y) is the ground between the feet; face as in art.hero. It sits
// on the half pixels of the figure (art.rect would go to whole ones, and the bag would tremble), and
// in the other hand where an umbrella is up.
const PAPER = [['#f3c25a', '#d9983a', '#fff0c4'], ['#8cc9b2', '#5d9a86', '#e4f6ec'], ['#f0a08c', '#cf6f62', '#ffe6dc']]
export function shoppingBag(g, x, y, face, n, wet) {
  const [paper, shade, label] = PAPER[n % PAPER.length], side = face % 4 ? face < 4 ? 2 : -2 : wet ? -7 : 7
  const r = (a, b, w, h, colour) => { g.fillStyle = colour; g.fillRect(a, b, w, h) }
  g.save()
  g.translate(Math.round(x * 2) / 2 + side, Math.round(y * 2) / 2)
  r(-2, -9, 1, 2, INK); r(1, -9, 1, 2, INK); r(-1, -10, 2, 1, INK)
  r(-3, -7, 6, 7, INK)
  r(-2, -6, 4, 5, paper); r(1, -6, 1, 5, shade); r(-2, -6, 4, 1, label); r(-1, -4, 2, 2, label)
  g.restore()
}
