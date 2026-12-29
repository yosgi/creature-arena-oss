// What the people of Maple Town wear, for trainer_art.js: one look for each of them, so that nobody
// on the street, in a room or on the train is seen twice. Data only; helpers as for Tide Town.
const wear = (hat, top, bottom, accent, own, more = {}) => ({
  hat, top0: top[0], top1: top[1], top2: top[2], bottom0: bottom[0], bottom1: bottom[1], accent0: accent, accent1: accent, noScarf: true, own, ...more })
const who = (face, style, skin, hair, eye, more = {}) => ({ face, style, skin, hair, eye, ribbon: hair, streak: null, ...more })
const TAN = '#d99a74', WARM = '#f0bf98', LIGHT = '#ffd3ae', PALE = '#ffdcc0', BROWN = '#b9794f'
const chin = (color, front, side) => ({ pal: { b: color }, bits: { front: [{ x: -4, y: 10, over: true, ink: 'b', rows: front }], side: [{ x: 0, y: 10, over: true, ink: 'b', rows: side }], back: [] } })
const moustache = color => chin(color, ['.bbbbbb.', 'bb.bb.bb'], ['..bbbb', '...bb.'])
const beard = color => chin(color, ['b......b', 'bbbbbbbb', '.bbbbbb.', '..bbbb..'], ['....bb', '..bbbb', '..bbb.', '...b..'])
const apron = (main, light) => ({ pal: { r: main, w: light }, chest: { front: ['.rrrr.', '.rwwr.', '.rrrr.', '.rrrr.', 'rrrrrr'], back: ['......', '......', '......', 'rrrrrr', '......'] } })
export const FOLK_LOOKS = {
  // The station and the train.
  maple_master: wear('conductor', ['1d2c52', '2f4a86', '5674b4'], ['23344f', '2f4468'], 'ffca59', who('firm', 'neat', WARM, '#d8d4cc', '#4a6a86'), moustache('#e8e4dc')),
  maple_driver: wear('conductor', ['5a2430', '8a3440', 'b8545a'], ['2c2c3c', '40405a'], 'ffe0a0', who('slim', 'ponytail', TAN, '#4a3040', '#5a3a2a', { ribbon: '#ffca59' })),
  maple_wood_guard: wear('conductor', ['2f5a42', '44805e', '6cab84'], ['2f3a34', '46564c'], 'ffe0a0', who('heart', 'curtain', LIGHT, '#b9763e', '#4a7a5a')),
  maple_rider: wear('beret', ['6a4a32', '8f6a48', 'b88e62'], ['4a4038', '62564a'], 'f0d9a8', who('round', 'neat', LIGHT, '#e2dcd2', '#5a5a72'), moustache('#f0ece4')),
  // The stalls and the games.
  maple_koi: wear('bucket', ['1f5a86', '3a86ba', '74b8e0'], ['f0e6d0', 'fff8ea'], 'ffd35a', who('firm', 'spiky', BROWN, '#3a2c34', '#4a3a2a')),
  maple_ring: wear('cap', ['b8602a', 'e58a3a', 'ffc06a'], ['3f4a6a', '56648a'], 'fff1c6', who('oval', 'twintails', LIGHT, '#5a3a5e', '#7a4a8a', { ribbon: '#8fdcc0' })),
  maple_granny: wear('bun', ['8a3a2e', 'b9563e', 'dc8462'], ['5a3a34', '745048'], 'fff6e4', who('round', 'neat', WARM, '#d8ccd0', '#5a4a4a'), apron('#f6e6c8', '#e9a63f')),
  maple_photo: wear('beret', ['2f2f42', '4a4a66', '74749a'], ['c8b490', 'e2d2b0'], 'ff8f6b', who('slim', 'bob', PALE, '#7a5cae', '#5a4a9a')),
  maple_judge: wear('bow', ['a8325a', 'dc5a86', 'ff9ab8'], ['f4e6ea', 'fff8fa'], 'ffd66b', who('heart', 'puffs', TAN, '#4a2f36', '#8a4a5a', { ribbon: '#ffd66b' })),
  maple_drummer: wear(null, ['8a2424', 'c23a34', 'ec6a54'], ['f4ead2', 'fffaf0'], '2c2233', who('firm', 'flame', TAN, '#2f2a3a', '#4a2a2a', { ribbon: '#f4ead2' })),
  maple_wheel: wear('visor', ['2a6a6a', '3f9a94', '84ccc0'], ['4a5a7a', '62749a'], 'ffe08a', who('oval', 'tousled', PALE, '#d0884a', '#4a7a6a')),
  maple_starter: wear('visor', ['c0a020', 'f0d040', 'fff09a'], ['b83a34', 'dc5a4a'], 'ffffff', who('slim', 'ponytail', BROWN, '#2c2430', '#3a2a2a', { ribbon: '#dc5a4a' })),
  maple_parcels: wear('mail', ['2f4f7a', '4a78b0', '84aedc'], ['7a5a3a', '9a7850'], 'ffd35a', who('firm', 'neat', TAN, '#6a4a30', '#4a5a7a'), beard('#7a563a')),
  maple_painter: wear('beret', ['d8c8a8', 'f0e4c8', 'fffaec'], ['4a6a9a', '6488ba'], 'e2566a', who('round', 'plaits', LIGHT, '#c8683a', '#4a7a5a', { ribbon: '#4aa9c4' })),
  // The people of the street (server/stories/maple_folk.py).
  maple_nine: wear('beanie', ['5a6a3a', '86984e', 'b4c478'], ['5a4a62', '74627e'], 'ffe9b0', who('round', 'bob', PALE, '#e6b04a', '#5a8a4a')),
  maple_treat: wear('flower', ['b0486a', 'e0708a', 'ffa8b4'], ['5a6aa0', '7486c0'], 'fff4e0', who('heart', 'swept', TAN, '#6a3a3a', '#a85a4a')),
  maple_boots: wear('bucket', ['4a5a3a', '6a7c50', '94a676'], ['4a4038', '625648'], 'd8c89a', who('firm', 'neat', BROWN, '#c8c0b4', '#4a5a4a'), beard('#d8d0c4')),
  maple_dizzy: wear('phones', ['6a3a9a', '9a62cc', 'c89cf0'], ['f0c040', 'ffe07a'], 'ffffff', who('oval', 'spiky', LIGHT, '#3f8fa0', '#7a4ab0')),
  maple_nodder: wear('glasses', ['4a8a8a', '74bcb4', 'b0e4d8'], ['4a5268', '646e88'], 'ffffff', who('slim', 'swept', PALE, '#b8a06a', '#3a7a86')),
  maple_moth: wear('bun', ['3a3466', '5c5496', '8c84c4'], ['2c2a4a', '403c66'], 'ffe9a0', who('oval', 'long', WARM, '#8a7a9a', '#6a5a9a')),
  maple_third: wear(null, ['d8d8e0', 'f4f4f8', 'ffffff'], ['2f7a5a', '48a47a'], 'e2563f', who('round', 'flame', TAN, '#a84a2a', '#5a3a2a', { ribbon: '#e2563f' })),
  maple_quilt: wear('blossom', ['4a6a86', '6c92ae', 'a0c2d4'], ['e0ccb0', 'f4e6d0'], 'fff4e0', who('round', 'puffs', LIGHT, '#5a4438', '#4a6a7a', { ribbon: '#f0a0b0' }), apron('#fff4e4', '#f0a0b0')),
  // The gym's apprentices.
  maple_mili: wear('toque', ['8a6a1e', 'c89a34', 'f0c864'], ['5a4636', '745c48'], 'fffaf0', who('round', 'plaits', LIGHT, '#4a6a4a', '#5a7a3a', { ribbon: '#e2563f' }), apron('#fffaf0', '#8fc65a')),
  maple_qizhou: wear('toque', ['2f5a7a', '4a86aa', '84b8d4'], ['3a3a4a', '52526a'], 'fffaf0', who('slim', 'swept', TAN, '#3a3040', '#4a6a8a'), apron('#fffaf0', '#4a86aa')),
  // Behind the doors.
  maple_teamaster: wear('bun', ['3f5a42', '5c8262', '8cb08a'], ['4a4238', '625848'], 'f2ead6', who('slim', 'neat', WARM, '#c4beb4', '#4a5a42'), beard('#d4cec4')),
  maple_teaguest: wear('blossom', ['5a5a8a', '8080b4', 'b0b0dc'], ['4a4a62', '62627e'], 'fff6e4', who('oval', 'neat', LIGHT, '#e8e4ec', '#5a5a8a')),
  maple_sweets: wear('bow', ['c04a80', 'f07aa8', 'ffb4d0'], ['8adccc', 'b4f0e4'], 'fffaf0', who('heart', 'twintails', PALE, '#f0a0c0', '#c04a80', { ribbon: '#7ed0c8' }), apron('#fffaf0', '#ff9fbd')),
  maple_toymaker: wear('glasses', ['a85a2a', 'd4803c', 'f4ac68'], ['3f5a7a', '56769a'], 'ffe9b0', who('round', 'tousled', WARM, '#8a8078', '#4a6a8a'), moustache('#a09688')),
  maple_clockman: wear('glasses', ['4a3a2a', '6c563e', '96795a'], ['3a3430', '524a42'], 'ffd35a', who('slim', 'neat', LIGHT, '#efece6', '#5a5a6a'), beard('#f4f2ec')),
  maple_gardener: wear('bucket', ['3a6a5a', '5a9480', '92c4ac'], ['6a5a42', '84725a'], 'f0ead0', who('oval', 'neat', TAN, '#dcd8d0', '#4a7a5a'), moustache('#ece8e0')),
  maple_night: wear('none', ['b0c4c8', 'dceaea', 'fbffff'], ['3a4a5a', '4e6276'], '8fe0c8', who('firm', 'curtain', WARM, '#2f3a4a', '#4a5a6a')),
  maple_visitor: wear('beanie', ['c8a030', 'f0cc50', 'ffec9a'], ['8a5a7a', 'aa7a9a'], 'fffaf0', who('round', 'puffs', LIGHT, '#7a5238', '#5a7a4a', { ribbon: '#e2566a' })),
  // Two who would like to look dangerous.
  maple_slant: wear('none', ['2a2430', '443a4e', '6a5c78'], ['4a3038', '64424c'], 'e2563f', who('slim', 'spiky', PALE, '#d8b040', '#6a4a3a')),
  maple_sulk: wear('beanie', ['5a2a3a', '86405a', 'b06a84'], ['2f3040', '44465a'], 'd8d0c0', who('firm', 'tousled', TAN, '#4a4452', '#4a3a3a')),
}
