// The people of the village without shadows, and the two who really live in the valley. They are painted like
// everybody else in the game (trainer_art.js), with a thing of their own beside them: a basket of flowers, a
// flatbread, a hay fork. valley.js draws them; it leaves out the shadow under those who are not there.
import { lookOf, paintReach, CELL } from '../trainer_art.js'

const who = (face, style, skin, hair, eye, more = {}) => ({ face, style, skin, hair, eye, ribbon: hair, streak: null, ...more })
const wear = (hat, top, bottom, accent, own, more = {}) => ({
  hat, top0: top[0], top1: top[1], top2: top[2], bottom0: bottom[0], bottom1: bottom[1], accent0: accent, accent1: accent, noScarf: true, own, ...more })
const LIGHT = '#ffd3ae', WARM = '#f0bf98', TAN = '#d99a74'
// Hats seen the same from every side.
const topped = (pal, y, rows) => ({ pal, bits: Object.fromEntries(['front', 'side', 'back'].map(way => [way, [{ x: -10, y, over: true, cap: true, ink: 'k', rows }]])) })
const STRAWHAT = topped({ k: '#5a4326', D: '#d9ae55', L: '#f6dd92', M: '#b88a3e', P: '#b0533f' }, -4, [
  '.......LLLDDD.......', '......LLLDDDDM......', '.....LLLDDDDDDM.....', '.....PPPPPPPPPP.....', '..LLLLDDDDDDDDDDMM..', 'LLLLDDDDDDDDDDDDDMMM', '...MMMMMMMMMMMMMM...'])
// The traveller pulls his hat down; what is under the brim stays in the dark.
const WIDEHAT = topped({ k: '#2c2226', D: '#6f5a4a', L: '#8d7560', M: '#4f4038', P: '#b98a4b' }, 1, [
  '......LLLDDDDD......', '.....LLDDDDDDDM.....', '.....LDDDDDDDMM.....', '.....PPPPPPPPPP.....', '..LLLDDDDDDDDDDDMM..', 'LLLDDDDDDDDDDDDDDMMM', 'MMMMMMMMMMMMMMMMMMMM'])
const APRON = c => ({ front: ['......', c.repeat(6), c.repeat(6), c.repeat(6), c.repeat(6)], side: ['......', '...' + c.repeat(3), '...' + c.repeat(3), '...' + c.repeat(3), '...' + c.repeat(3)], back: ['......', '......', '......', c.repeat(6), '......'] })
const LOOKS = {
  granny: wear('bun', ['6d3a5c', '8d4f77', 'b87398'], ['4a2c3c', '5c3850'], 'ffd873', who('round', 'neat', LIGHT, '#ded8dc', '#6b4a5c'),
    { gown: { rows: 5, from: 3, to: 6, colors: ['#5a3352', '#74446a', '#a06a90'], front: 'a' }, pal: { a: '#f4e3c4', w: '#f4e3c4' }, chest: APRON('w') }),
  alu: wear('toque', ['9c4630', 'c65f3d', 'ea8c57'], ['3d3546', '4d4356'], 'fff4dc', who('round', 'spiky', WARM, '#5b3428', '#5a3a2a'),
    { pal: { w: '#fff4dc' }, chest: APRON('w') }),
  gu: wear(null, ['466042', '5e7d57', '86a873'], ['4a392e', '5b4638'], 'e8d8a8', who('firm', 'neat', TAN, '#8b6b4b', '#5a4a34'), STRAWHAT),
  kid1: wear(null, ['b07a28', 'e0a13f', 'f8cd73'], ['3c4a66', '4b5c7c'], 'fff1c6', who('round', 'tousled', LIGHT, '#7a3b2b', '#a85a3c')),
  kid2: wear(null, ['3f7286', '5a93a8', '8cc3cd'], ['84402f', 'a5503f'], 'ffffff', who('round', 'twintails', LIGHT, '#4a3c58', '#5a4a7a', { ribbon: '#ee6a58' })),
  kid3: wear(null, ['8a3a52', 'b0516a', 'd97b8d'], ['4a392e', '5b4638'], 'fff1c6', who('round', 'bob', LIGHT, '#a5763a', '#8a5a2c')),
  guest: wear(null, ['36465a', '4c6076', '6f879e'], ['332f3c', '3f3a48'], 'b0533f', who('slim', 'neat', '#b98668', '#3b3240', '#3b3240'), { ...WIDEHAT, chest: { back: ['.uuuu.', 'uvvvvu', 'uuuuuu', 'uuuuuu', '.uuuu.'] }, pal: { ...WIDEHAT.pal, u: '#7c5a34', v: '#a67d48' } }),
  // Auntie Pomegranate with the red kerchief, and her boy.
  auntie: wear(null, ['8a2f36', 'b8434a', 'dc6e64'], ['4a3a52', '62506c'], 'f2c46a', who('oval', 'plaits', TAN, '#4a2c2a', '#6a3a2a', { ribbon: '#f2c46a' }),
    { ...topped({ k: '#4a1f26', D: '#c8443f', L: '#ec7a62', M: '#8f2e34', P: '#ffe0a0' }, -1, ['......LLLDDDD.......', '....LLLDDPDDDDM.....', '...LLDPDDDDDPDMM....', '...LDDDDDPDDDDDM....', '...DDDDDDDDDDDMM....']), gown: { rows: 4, from: 3, to: 5, colors: ['#54405c', '#6a5474', '#f2c46a'] } }),
  tinder: wear(null, ['a8581f', 'e08a34', 'ffbe68'], ['4a3a52', '62506c'], 'fff1c6', who('round', 'spiky', TAN, '#6a2f22', '#8a4a2a', { streak: '#e0683a' })),
}
export const SMALL = new Set(['kid1', 'kid2', 'kid3', 'tinder'])
const SCARF = { guest: '#b0533f' }
export const specOf = kind => ({ ...lookOf(0, LOOKS[kind]), scarf: SCARF[kind] || null })
export const WIDE = 52, HIGH = 52, FEET = [26, 46]

const petal = (r, x, y, k = 0) => { const c = ['#f0644e', '#ffa04f', '#ffd8c0', '#f0527c'][k % 4]; r(x - 1, y - 2, 3, 5, c); r(x - 2, y - 1, 5, 3, c); r(x, y, 1, 1, '#ffe58a') }
const INK = '#38232f'
// What they carry. (x, y) is the ground between the feet; d is 1 looking right, -1 left.
const THINGS = {
  basket(r, x, y) {
    for (let k = 0; k < 4; k++) petal(r, x + 1 + k * 2.6, y - 10 - (k % 2), k)
    r(x - 1, y - 9, 12, 7, INK); r(x, y - 8, 10, 5, '#9a6236'); r(x, y - 8, 10, 2, '#d59a5a'); for (let k = 1; k < 9; k += 3) r(x + k, y - 5, 2, 1, '#d59a5a')
  },
  bread(r, x, y) { r(x - 6, y - 2, 13, 5, INK); r(x - 5, y - 3, 11, 7, INK); r(x - 3, y - 4, 7, 9, INK); r(x - 5, y - 1, 11, 3, '#c5813a'); r(x - 3, y - 3, 7, 7, '#c5813a'); r(x - 4, y - 2, 9, 4, '#f0c274'); r(x - 2, y - 3, 5, 1, '#fff0b8'); for (const [a, b] of [[-2, 0], [2, -1], [0, 1]]) r(x + a, y + b, 1, 1, '#a9672f') },
  // Beside him, so that his face stays free; up: a tuft of hay on the prongs.
  fork(r, x, y, up) { for (let k = 0; k < 28; k++) { r(x - 10 - k * .15, y - 1 - up - k, 2, 1, k % 6 ? '#b87c46' : '#8a5630'); r(x - 11 - k * .15, y - 1 - up - k, 1, 1, INK) } r(x - 19, y - 30 - up, 10, 2, '#5f5d68'); for (let k = 0; k < 3; k++) r(x - 19 + k * 4, y - 36 - up, 2, 7, '#a5a3ac'); if (up) for (let k = 0; k < 14; k++) r(x - 23 + k * 1.2, y - 39 - up + (k * 5) % 7, 4, 2, k % 3 ? '#e8c35d' : '#b98a35') },
}
const DIRECTION = { side: 0, back: 1, front: 3 }
// One picture: view 'front', 'side' (looking right) or 'back'. pose: '' standing or walking (step 0-3), 'sit', 'hold' (the bread
// before the chest), 'fork0', 'fork1', 'fall'.
export function paintFolk(g, kind, view, pose = '', step = 0) {
  const spec = specOf(kind), direction = DIRECTION[view], r = (x, y, w, h, c) => { g.fillStyle = c; g.fillRect(Math.floor(x), Math.floor(y), w, h) }
  const frame = step % 4 ? [0, 1, 3, 4][step % 4] : null, [fx, fy] = FEET
  const carry = kind === 'granny' && pose !== 'sit' && THINGS.basket
  g.save()
  if (pose === 'fall') { g.translate(fx + 14, fy - 7); g.rotate(1.35); g.translate(-fx, -fy + 8) }
  if (carry && view === 'back') carry(r, fx + 5, fy, 1)
  g.save(); g.translate(fx - CELL / 2, fy - 31)
  const hands = pose === 'hold' ? [[-4, -7], [3, -7]] : pose.startsWith('fork') ? [[-8, pose === 'fork1' ? -9 : -7], null] : null
  paintReach(g, spec, direction, hands, frame, pose === 'sit' ? 'sit' : null)
  g.restore()
  if (carry && view !== 'back') carry(r, view === 'side' ? fx + 1 : fx - 15, fy, 1)
  if (pose === 'hold') THINGS.bread(r, view === 'side' ? fx + 6 : fx, fy - 8)
  if (pose.startsWith('fork')) THINGS.fork(r, fx, fy, pose === 'fork1' ? 5 : 0)
  g.restore()
}
// The flatbread by itself, while it is in the air.
export const paintBread = (g, x, y) => THINGS.bread((a, b, w, h, c) => { g.fillStyle = c; g.fillRect(a, b, w, h) }, x, y)
export { petal }
