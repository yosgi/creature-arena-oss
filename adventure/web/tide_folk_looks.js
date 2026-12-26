// The twelve people of Tide Town without a shop (server/stories/tide_folk.py): what they wear, for
// trainer_art.js, and which of the eight figures they are painted over. Data only.
const wear = (hat, top, bottom, accent, own, more = {}) => ({
  hat, top0: top[0], top1: top[1], top2: top[2], bottom0: bottom[0], bottom1: bottom[1], accent0: accent, accent1: accent, noScarf: true, own, ...more })
const who = (face, style, skin, hair, eye, more = {}) => ({ face, style, skin, hair, eye, ribbon: hair, streak: null, ...more })
const TAN = '#d99a74', PALE = '#ffdcc0', WARM = '#f0bf98', LIGHT = '#ffd3ae'
// A short grey beard, in front of the head.
const beard = color => ({ pal: { b: color }, bits: { front: [{ x: -4, y: 11, over: true, ink: 'b', rows: ['b......b', 'bbbbbbbb', '.bbbbbb.', '..bbbb..'] }], side: [{ x: 0, y: 11, over: true, ink: 'b', rows: ['....bb', '..bbbb', '..bbb.', '...b..'] }], back: [] } })
export const FOLK_LOOKS = {
  tide_shelly: wear(null, ['a8443a', 'd8604c', 'f08a6c'], ['2f5a62', '3f7680'], 'f4f0e2', who('round', 'ponytail', TAN, '#4a2f36', '#5a3a2a', { ribbon: '#ffd35a' })),
  tide_hank: wear(null, ['3a4a6a', 'e8e2d2', 'fbf8ee'], ['3a3a4a', '52526a'], 'c8503f', who('firm', 'flame', TAN, '#4a2f36', '#5a3a2a', { ribbon: '#c8503f' })),
  tide_nettie: wear('bun', ['3a5a5e', '5a8286', '86aaa8'], ['4a4058', '645a76'], 'e9dcb8', who('oval', 'neat', WARM, '#e4dfe2', '#5a5571')),
  tide_skipper: wear('conductor', ['1f2f4c', '2f4a74', '4a6a9a'], ['e0d8c4', 'f4eee0'], 'ffca59', who('firm', 'neat', WARM, '#d8d4cc', '#4a6a86'), beard('#e4e0d8')),
  tide_farmer: wear('bucket', ['5a7038', '7e9a4e', 'a4c06c'], ['4a4a62', '62627e'], 'f0dca0', who('round', 'neat', TAN, '#8a8078', '#5a4a34')),
  tide_juju: wear('bow', ['b03a3a', 'dc5a4c', 'f58a6b'], ['5a7038', '7e9a4e'], 'fff1c6', who('heart', 'plaits', LIGHT, '#b9502e', '#4a7a3a', { ribbon: '#8fc65a' })),
  tide_pitter: wear(null, ['c88a1e', 'f0b92f', 'ffe07a'], ['3a5a86', '4f7ab0'], 'ffffff', who('round', 'twintails', PALE, '#4a4a78', '#4a5ab0', { ribbon: '#f58a6b' })),
  tide_patter: wear('cap', ['2f7a5a', '4aa67c', '84d0a4'], ['5a4a3a', '7a6450'], 'ffffff', who('round', 'tousled', PALE, '#4a4a78', '#4a5ab0')),
  tide_indigo: wear(null, ['2c3a78', '4456a4', '7a8cd0'], ['cfd6ea', 'e6ebf6'], 'ffffff', who('slim', 'curtain', PALE, '#3a3a62', '#4a5ab0')),
  tide_woolsey: wear('beanie', ['7a3a44', 'a8525c', 'd08084'], ['4a4a54', '626270'], 'f1e4c4', who('oval', 'neat', LIGHT, '#efeae0', '#5a6a86'), beard('#f4f0e6')),
  tide_penny: wear('mail', ['1f6a7a', '3494a4', '74c8cc'], ['7a4a3a', '9a6450'], 'ffd35a', who('heart', 'bob', LIGHT, '#e0a050', '#3a7a86')),
  // The skewer cook: a white cap and a red apron over a dark shirt.
  tide_cook: wear('toque', ['2a3040', '3c4658', '56637a'], ['3a3a4a', '52526a'], 'f2b63f', who('firm', 'spiky', TAN, '#3a2c34', '#5a3a2a'),
    { pal: { r: '#d8503c', w: '#fff6e2' }, chest: { front: ['.rrrr.', '.rwwr.', '.rrrr.', '.rrrr.', 'rrrrrr'], back: ['......', '......', '......', 'rrrrrr', '......'] } }),
  tide_dowell: wear('beret', ['8a5a2c', 'b87e42', 'dca868'], ['3a4a5a', '4f6478'], 'fff1c6', who('slim', 'spiky', WARM, '#6a4a36', '#5a3a2a')),
}
// Name in the source language -> [figure, look].
export const DRESS = {
  石花: [1, 'tide_shelly'], 阿夯: [4, 'tide_hank'], 梭婆婆: [0, 'tide_nettie'], 老帆: [4, 'tide_skipper'],
  禾伯: [0, 'tide_farmer'], 小枣: [3, 'tide_juju'], 滴滴: [3, 'tide_pitter'], 哒哒: [0, 'tide_patter'],
  蓝姨: [5, 'tide_indigo'], 绒爷爷: [2, 'tide_woolsey'], 阿笺: [7, 'tide_penny'], 刨子叔: [6, 'tide_dowell'],
}
