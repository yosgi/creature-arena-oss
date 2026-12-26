// The four people of Starfall Lake (server/stories/lake_folk.py): what they wear, for trainer_art.js.
// Data only; the helpers are the same as for Tide Town.
const wear = (hat, top, bottom, accent, own, more = {}) => ({
  hat, top0: top[0], top1: top[1], top2: top[2], bottom0: bottom[0], bottom1: bottom[1], accent0: accent, accent1: accent, noScarf: true, own, ...more })
const who = (face, style, skin, hair, eye, more = {}) => ({ face, style, skin, hair, eye, ribbon: hair, streak: null, ...more })
const TAN = '#d99a74', WARM = '#f0bf98', LIGHT = '#ffd3ae'
// A grey moustache for one brother and a full beard for the other: alike, and never the same.
const face = (color, front, side) => ({ pal: { b: color }, bits: { front: [{ x: -4, y: 10, over: true, ink: 'b', rows: front }], side: [{ x: 0, y: 10, over: true, ink: 'b', rows: side }], back: [] } })
export const FOLK_LOOKS = {
  lake_bobber: wear('bucket', ['8a3a34', 'b8564a', 'd87e6a'], ['3f4a5c', '566478'], 'f2e6c8', who('round', 'neat', TAN, '#e2ded6', '#4a5a72'),
    face('#ece8e0', ['.bbbbbb.', 'bb.bb.bb'], ['..bbbb', '...bb.'])),
  lake_sinker: wear('beanie', ['2c4a58', '42687a', '688c9c'], ['4a443c', '645c50'], 'c9d6d2', who('firm', 'neat', TAN, '#c8c4bc', '#4a5a72'),
    face('#d2cec6', ['b......b', 'bbbbbbbb', '.bbbbbb.', '..bbbb..'], ['....bb', '..bbbb', '..bbb.', '...b..'])),
  lake_sedge: wear('bun', ['5c6a34', '82924a', 'aab86c'], ['6a5238', '8a6c4a'], 'efe2b4', who('oval', 'neat', WARM, '#6a4e38', '#5a6a3a')),
  lake_dipper: wear(null, ['2a3468', '40509a', '6c80c8'], ['3a3a5c', '52527c'], 'ffe28a', who('round', 'tousled', LIGHT, '#3a3658', '#4a5ab0')),
}
