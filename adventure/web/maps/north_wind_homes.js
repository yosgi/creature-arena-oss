// North Wind Mountain: the three households: sheep fold, smithy and tea stall.
import { onTop } from '../world/on_top.js'
import { bearer, faceNear } from '../world/watcher.js'
import { INK, PEN, SNOW, TILE, WOOD, at, clamp, clock, ease, lerp, span, spots, wind } from './north_wind_kit.js'
import { call, flag, heart, mon, person } from './north_wind_people.js'

export function fold(art, c, objects, north, t, ids, calls) {
  const [x0, y0, x1, y1] = PEN, open = north.gate, has = north.mats.includes('north_rope')
  const X0 = x0 * TILE + 12, X1 = x1 * TILE + 12, Y0 = y0 * TILE + 14, Y1 = y1 * TILE + 14
  const post = (x, y, lean = 0) => { art.line(x, y + 1, x + lean, y - 17, INK, 6); art.line(x, y, x + lean, y - 16, '#9a6a45', 4); art.rect(x + lean - 3, y - 19, 6, 3, SNOW) }
  const rail = (xa, ya, xb, yb) => { for (const h of [6, 13]) { art.line(xa, ya - h, xb, yb - h, INK, 4); art.line(xa, ya - h, xb, yb - h, '#b98452', 2.4) } }
  for (const y of [Y0, Y1]) objects.push([y, () => {
    for (let x = X0; x < X1 - 1; x += TILE) rail(x, y, Math.min(X1, x + TILE), y)
    for (let x = X0; x <= X1; x += TILE) post(x, y, !has && y === Y0 && x === X0 + 72 ? 5 : 0)
  }])
  for (let y = y0; y < y1; y++) {
    const a = y * TILE + 14, b = a + TILE
    objects.push([a + 12, () => { rail(X0, a, X0, b); if (y !== 17 && y !== 16 && y !== 18) rail(X1, a, X1, b); if (y > y0) { post(X0, a); if (y !== 18) post(X1, a) } }])
  }
  // The low gate for the sheep, two tiles wide with a low lintel; people wait outside.
  const g0 = 17 * TILE + 2, g1 = 19 * TILE - 2
  objects.push([g1, () => {
    post(X1, g0); post(X1, g1)
    for (const y of [g0, g1]) flag(art, c, X1, y - 12, 18, ['#d9584c', '#fff4e0'], t, y)
    art.line(X1, g0 - 19, X1, g1 - 19, INK, 5); art.line(X1, g0 - 19, X1, g1 - 19, '#cf6d55', 3)
    if (!open) rail(X1, g0, X1, g1)
    else { rail(X1, g1, X1 + 30, g1 + 5); art.line(X1 + 30, g1 + 6, X1 + 30, g1 - 10, INK, 4) }
  }])
  const wool = (u, v, face, walk, n, pet) => {
    art.oval(u, v + 1, 10, 3, '#5c778555')
    mon(art, ids, 'mareep', u, v - (walk ? Math.abs(Math.sin(t * 11 + n)) * 2 : 0), face, 28, t + n, walk ? 'Walk' : 'Idle')
    if (pet) heart(art, u, v - 32 - Math.sin(t * 4 + n) * 2)
  }
  if (north.sheep) north.sheep.forEach(([x, y, face, walk, inside], n) => {
    const [u, v] = ease('sheep' + n, x, y, t)
    objects.push([v, () => { wool(u, v, face, walk, n); if (!inside && faceNear(u, v, 84) !== null) { art.oval(u + 9, v - 26, 1.6, 2.4, '#bfe8fa'); art.oval(u + 12, v - 22, 1.3, 2, '#bfe8fa') } }])
  })
  else if (has) for (let n = 0; n < 3; n++) {
    // Stays in the pen afterwards; everyone crowds to the fence when someone comes.
    const close = faceNear(15 * TILE + 12, 21 * TILE, 80) !== null
    const k = t * .16 + n * 2.3, dest = close ? [13.4 * TILE + n * 30, 19.4 * TILE] : [(14.5 + Math.sin(k) * 1.7) * TILE, (17.6 + Math.sin(k * 1.7 + n) * 1.3) * TILE]
    const old = spots.get('fold' + n), [u, v] = ease('fold' + n, ...dest, t), walk = !!old && Math.hypot(dest[0] - u, dest[1] - v) > 6
    const baa = north.fx.some(e => e[1] === 'baa' && clock('fx' + e[0], e[4], t) < 2)
    objects.push([v, () => wool(u, v, close ? 0 : Math.cos(k) > 0 ? 6 : 2, walk, n, baa)])
  }
  const [u, v] = at(20, 20)
  if (north.step !== 'soup') objects.push([v, () => { person(art, c, 'qiu', u, v, faceNear(u, v, 70) ?? (has ? 0 : 6), { t, lift: !has && t % 3 < .8 ? Math.abs(Math.sin(t * 8)) * 2 : 0 }); if (calls.has('north_rope')) onTop(c, () => call(art, u, v, t)) }])
}
const TRAIL = [[46, 20], [49, 24], [45, 27], [49, 29], [51, 33]]
function prints(art, a, b, k = 1) {
  const [u, v] = at(...a), [x, y] = at(...b), d = Math.hypot(x - u, y - v), n = Math.floor(d / 13)
  for (let i = 1; i < n * k; i++) {
    const s = i % 2 ? 3 : -3, p = u + (x - u) * i / n - (y - v) / d * s, q = v + (y - v) * i / n + (x - u) / d * s
    art.oval(p, q, 2.6, 2, '#7d97a5'); art.oval(p, q + .5, 1.8, 1.2, '#5f7a8a')
  }
}
// A nest of rocks to hide a little one: two large ones with a dark gap between.
function nook(art, c, u, v) {
  const { rect, oval } = art
  oval(u, v + 3, 27, 6, '#5c778566'); oval(u + 1, v - 5, 13, 13, INK); oval(u + 1, v - 4, 11, 11, '#1b2532')
  stone(c, u - 15, v + 4, 21, 22); stone(c, u + 16, v + 4, 20, 18, true)
  rect(u - 7, v - 20, 17, 3, SNOW); rect(u - 9, v - 18, 21, 3, SNOW)
}
const poly = (c, x, y, w, h, points) => { c.beginPath(); for (const [a, b] of points) c.lineTo(x + a * w, y + b * h); c.closePath(); c.fill() }
function stone(c, x, y, w, h, flip) {
  const m = flip ? -1 : 1
  const shape = [[-.5, 0], [-.52, -.4], [-.34, -.82], [.05, -1], [.36, -.8], [.52, -.35], [.48, 0]]
  c.fillStyle = INK; poly(c, x, y + 1.5, (w + 4) * m, h + 4, shape)
  c.fillStyle = '#566c83'; poly(c, x, y, w * m, h, shape)
  c.fillStyle = '#7f96a9'; poly(c, x, y, w * m, h, [[-.5, -.05], [-.52, -.4], [-.34, -.82], [.05, -1], [.1, -.5], [-.12, -.08]])
  c.fillStyle = '#a9bcc9'; poly(c, x, y, w * m, h, [[-.42, -.42], [-.3, -.74], [-.02, -.6], [-.1, -.34]])
  c.fillStyle = SNOW; poly(c, x, y, w * m, h, [[-.45, -.58], [-.34, -.84], [.05, -1.06], [.38, -.84], [.45, -.62], [.26, -.7], [.1, -.58], [-.08, -.72], [-.24, -.56]])
}
function pot(art, u, v) {
  art.oval(u, v, 9, 4, INK); art.rect(u - 9, v - 8, 18, 8, INK); art.rect(u - 8, v - 8, 16, 7, '#5b6672'); art.rect(u - 8, v - 8, 4, 7, '#8794a1'); art.oval(u, v - 8, 9, 3.4, INK); art.oval(u, v - 8, 7.4, 2.3, '#2b333c')
  art.rect(u + 3, v - 11, 5, 4, '#a5bcba'); art.rect(u + 2, v - 8, 2, 2, INK) // chipped
}
export function smith(art, c, objects, north, t, ids, calls) {
  const n = north.trail, home = n === 7
  if (north.step !== 'soup') {
    const [u, v] = at(55, 18)
    objects.push([v, () => { person(art, c, 'tie', u, v, faceNear(u, v, 70) ?? 0, { t, hammer: home }); if (calls.has('stone')) onTop(c, () => call(art, u, v, t)) }])
  }
  if (!home) {
    prints(art, [51, 18], TRAIL[0])
    for (let k = 1; k <= Math.min(4, n - 1); k++) prints(art, TRAIL[k - 1], TRAIL[k])
    const shown = Math.max(1, Math.min(4, n))
    const [a, b] = at(...TRAIL[1]), [d, e] = at(...TRAIL[2]), [g, h] = at(...TRAIL[3])
    if (n <= 1) { const [u, v] = at(...TRAIL[0]); for (let k = 0; k < 6; k++) art.oval(u - 9 + k % 3 * 9, v - 3 + Math.floor(k / 3) * 7, 3, 2.3, '#5f7a8a') }
    if (shown >= 2) objects.push([b, () => { c.save(); c.lineWidth = 5; c.strokeStyle = INK; c.beginPath(); c.arc(a, b - 4, 6, Math.PI * .75, Math.PI * 1.75); c.stroke(); c.lineWidth = 3; c.strokeStyle = '#9aa6b0'; c.stroke(); c.restore(); art.rect(a + 4, b - 9, 2, 2, '#e8eef2') }])
    if (n === 3) objects.push([e, () => pot(art, d, e)])
    if (shown >= 4) objects.push([h, () => { art.line(g - 9, h + 1, g + 5, h - 11, INK, 5); art.line(g - 9, h, g + 5, h - 11, '#b98452', 3); art.rect(g + 3, h - 14, 6, 4, WOOD); art.rect(g - 12, h - 1, 4, 3, '#9aa6b0') }])
    if (shown >= 2 && n < 6) for (const [x, y] of [TRAIL[shown - 1]]) { const [u, v] = at(x, y); if (Math.sin(t * 3) > .6) { art.rect(u + 8, v - 16, 1, 7, '#fff8c8'); art.rect(u + 5, v - 13, 7, 1, '#fff8c8') } }
  }
  if (n === 5) {
    // Three crevices to hide in.
    for (const [x, y] of [[51, 33], [43, 30], [54, 27]]) { const [u, v] = at(x, y); objects.push([v - 1, () => { nook(art, c, u, v) }]) }
  }
  if (north.aron) {
    const [x, y, mode, face, walk] = north.aron, [u, v] = ease('aron', x, y, t), age = mode === 'full'
    objects.push([v, () => {
      if (mode === 'hide') {
        c.save(); c.beginPath(); c.rect(u - 9, v - 13, 18, 15); c.clip(); mon(art, ids, 'aron', u, v + 6 + Math.max(0, Math.sin(t * 1.7)) * 5, 0, 24, t); c.restore()
      } else {
        art.oval(u, v + 1, 9, 3, '#5c778566')
        const fat = age ? 1.14 : 1
        c.save(); c.translate(u, v - (mode === 'dash' ? Math.abs(Math.sin(t * 20)) * 4 : 0)); c.scale(fat, 1); mon(art, ids, 'aron', 0, 0, face, 24, t, walk ? 'Walk' : 'Idle'); c.restore()
        if (mode === 'dash') for (let k = 1; k < 4; k++) art.oval(u - 6 * k, v + 1, 5 - k, 3 - k * .6, '#eef5f8aa')
        if (mode === 'eat') for (let k = 0; k < 3; k++) { const p = (t * 3 + k / 3) % 1; art.rect(u - 12 - p * 8, v - 7 - Math.sin(p * 3) * 7, 2, 2, '#8794a1') }
      }
    }])
  }
  if (north.pot) objects.push([north.pot[1], () => pot(art, ...north.pot)])
  else if (n === 4 || n === 5) objects.push([bearer()[1] + .5, () => { const [x, y] = bearer(); c.save(); c.translate(x + 10, y - 3); c.scale(.72, .72); pot(art, 0, 0); c.restore() }])
  for (const [x, y, age] of north.nails || []) {
    const k = clamp(clock('nail' + x + ',' + y, age, t) / .5, 0, 1), up = Math.sin(k * Math.PI) * 20
    objects.push([y, () => { art.oval(x, y + 1, 5, 2, '#5c778566'); art.line(x - 3, y - 1 - up, x + 3, y - 6 - up, INK, 4.6); art.line(x - 3, y - 1 - up, x + 3, y - 6 - up, '#d5dde3', 2.4); art.line(x, y - 9 - up, x + 6, y - 4 - up, INK, 4.6); art.line(x + 1, y - 8 - up, x + 5, y - 4 - up, '#d5dde3', 2.4); if (Math.sin(t * 5 + x) > .7) art.rect(x + 1, y - 12, 2, 5, '#fff8c8') }])
  }
  if (home && north.step !== 'soup') {
    const [u, v] = at(49, 18), munch = north.fx.find(e => e[1] === 'burp2'), k = munch ? clock('fx' + munch[0], munch[4], t) : 9
    objects.push([v, () => {
      art.oval(u, v + 1, 9, 3, '#5c778566'); c.save(); c.translate(u, v); c.scale(k > 1.4 && k < 1.8 ? 1.15 : 1, k > 1.4 && k < 1.8 ? .9 : 1); mon(art, ids, 'aron', 0, 0, 0, 24, t); c.restore()
      if (k < 1.3) { art.rect(u - 8, v - 12 + Math.sin(t * 20), 9, 2, '#dfe6ec'); art.oval(u - 9, v - 11, 3, 2.4, '#dfe6ec') }
      if (k > 1.4 && k < 3) { const p = span(k, 1.4, 2); art.line(u + 8 + p * 12, v - 9 - Math.sin(p * Math.PI) * 14, u + 12 + p * 12, v - 5 - Math.sin(p * Math.PI) * 14, '#c3ccd4', 2) }
    }])
  }
}
export function tea(art, c, objects, north, t, ids, calls) {
  const has = north.mats.includes('timber'), [u, v] = at(28, 31)
  if (north.step !== 'soup') objects.push([v, () => { person(art, c, 'nuan', u, v, faceNear(u, v, 70) ?? 0, { t, ladle: true, lean: Math.sin(t * 1.4) * .03 }); if (calls.has('timber')) onTop(c, () => call(art, u, v, t)) }])
  const puff = (x, y, n, tilt = 0, squash = 1, spin = null) => {
    c.save(); c.translate(x, y); if (tilt) c.rotate(tilt); c.scale(2 - squash, squash)
    mon(art, ids, 'hoppip', 0, 0, spin === null ? 0 : Math.floor(spin) % 8, 25, t + n); c.restore()
  }
  // Back home: once around the old lady's head, then down beside the kettle.
  const rest = n => [22.2 * TILE + n * 17, 34.1 * TILE - Math.abs(Math.sin(t * 1.6 + n)) * 3]
  const twirl = north.fx.some(e => e[1] === 'spin' && clock('fx' + e[0], e[4], t) < 2)
  for (const n of north.homed) {
    const live = north.tufts?.[n], k = live && live[2] === 'home' ? clock('home' + n, live[3], t) : 9, [a, b] = rest(n)
    const ring = span(k, 0, 2.2), angle = ring * Math.PI * 2 - Math.PI / 2
    const x = k < 2.2 ? u + Math.cos(angle) * 23 : lerp(u, a, span(k, 2.2, 3)), y = k < 2.2 ? v - 42 + Math.sin(angle) * 9 : lerp(v - 50, b, span(k, 2.2, 3))
    if (north.step !== 'soup') objects.push([k < 3 ? v + 30 : 34.4 * TILE, () => puff(x, y - (twirl ? 16 * Math.abs(Math.sin(t * 3)) : 0), n, 0, 1, twirl || k < 3 ? t * 12 : null)])
  }
  if (!has) north.tufts?.forEach(([tx, ty, mode], n) => {
    if (north.homed.includes(n)) return
    const [x, y] = ease('tuft' + n, tx, ty, t)
    const warn = wind.phase === 'warn'
    objects.push([y, () => {
      art.oval(x, y + 2, 7, 2.6, '#5c778555')
      if (mode === 'cling') {
        puff(x + Math.sin(t * 34) * .9, y, n, wind.x * .22, .84)
        // A ring of footprints upwind: stand here to shield it.
        const a = x - wind.x * 28, b = y - wind.y * 28
        c.save(); c.strokeStyle = '#fff3b8'; c.lineWidth = 1.6; c.setLineDash([4, 3]); c.lineDashOffset = -t * 9; c.beginPath(); c.ellipse(a, b + 2, 12, 7, 0, 0, 7); c.stroke(); c.restore()
        for (const s of [-3, 3]) art.oval(a + s, b + 2, 1.8, 2.8, '#fff3b8cc')
      } else if (mode === 'blown') puff(x, y - 12 - Math.sin(t * 7) * 4, n, t * 7, 1)
      else puff(x + (mode === 'roam' ? Math.sin(t * 1.3 + n) * 7 : 0), y - Math.abs(Math.sin(t * (mode === 'follow' ? 9 : 2.2) + n)) * (mode === 'follow' ? 5 : 8), n, wind.x * wind.force * .3, 1, mode === 'roam' && !warn ? t * 2 + n : null)
    }])
  })
  flag(art, c, 27.9 * TILE, 31.2 * TILE, 62, ['#cf4f43', '#fff4e0'], t, 1)
}
