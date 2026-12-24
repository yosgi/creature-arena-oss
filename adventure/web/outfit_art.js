// Costumes with a shape of their own: hoods, ears, tails, long gowns. Data only, since looks are
// also sent to the sprite worker. trainer_art.js draws them:
//   pal     colours for the letters in this outfit's pictures; s/t are skin and its shade, H/h/d hair
//   hood    picture from HOODS that covers the hair, and the face where it has no gap
//   bits    parts by view: x from the middle, y from the top of the head (from the shoulders with
//           at: 'body'), rows as text. over: in front of the head, otherwise behind the body.
//           ink: letter of another outline. when: only 'idle' or 'walk'.
//           hat: comes off when other headgear is worn. cap: the hair lies flat under it.
//           swing: how far the lower end moves.
//   chest   6 x 5 picture on the body, front and back
//   gown    rows downwards from the waist, first and last half width, [dark, middle, hem], sparkle
//   mantle  short cape over the shoulders: [light, middle, dark, hem]
//   mask    colour over mouth and chin
const mirror = rows => rows.map(r => [...r].reverse().join(''))
const pair = (x, y, rows, extra = {}) => [{ x, y, rows, ...extra }, { x: -x - rows[0].length, y, rows: mirror(rows), ...extra }]

// Two rows above the crown down to the chin, 16 wide. L light, m middle, D dark, g rim, h hair.
const HOOD = {
  front: ['....LLLLmmmm....', '..LLLLLmmmmmmm..', '.LLLLmmmmmmmmmD.', '.LLLmmmmmmmmmmD.', 'LLLmmmmmmmmmmmDD', 'LLmmmggggggmmmDD', 'LLmgghhhhhhggmDD', 'LLghhhhhhhhhhgDD', 'LLgh..hhhh..hgDD', 'LLg..........gDD', 'LLg..........gDD', 'LLmg........gmDD', '.LLmg......gmDD.', '..LmmggggggmDD..'],
  side: ['...LLLLLmmmm....', '..LLLLmmmmmmmm..', '.LLLmmmmmmmmmmm.', 'LLLmmmmmmmmmmmg.', 'LLmmmmmmmmmmmggh', 'LLmmmmmmmmmgghhh', 'LmmmmmmmmmghhhhH', 'Lmmmmmmmmghhhhh.', 'Lmmmmmmmgh...h..', 'Dmmmmmmmg.......', 'Dmmmmmmmg.......', 'DDmmmmmmmg......', '.DDmmmmmmmg.....', '..DDmmmmmmmgg...'],
  back: ['....LLLLmmmm....', '..LLLLLmmmmmmm..', '.LLLLmmmmmmmmmD.', '.LLLmmmmmmmmmmD.', 'LLLmmmmmmmmmmmDD', 'LLmmmmmmmmmmmmDD', 'LLmmmmmmmmmmmmDD', 'LLmmmmmmmmmmmmDD', 'LLmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmDDD', 'LmmmmmmmmmmmmDDD', '.DmmmmmmmmmmDDD.', '..DDmmmmmmDDDD..'],
}
export const HOODS = {
  hood: HOOD,
  // A pointed hood that hangs over the forehead.
  cowl: {
    front: ['......LLmm......', '....LLLmmmmm....', '..LLLLmmmmmmmm..', '.LLLmmmmmmmmmmD.', 'LLLmmmmmmmmmmmDD', 'LLmmmmmggmmmmmDD', 'LLmmmggDDggmmmDD', 'LLmggDDDDDDggmDD', 'LLgD..DDDD..DgDD', 'LLg..........gDD', 'LLg..........gDD', 'LLmg........gmDD', '.LLmg......gmDD.', '..LmmggggggmDD..'],
    side: ['.LLLLLLmmm......', 'LLLLLmmmmmmmm...', 'LLLLmmmmmmmmmm..', 'LLLmmmmmmmmmmmm.', 'LLmmmmmmmmmmmmmg', 'LLmmmmmmmmmmmggg', 'LmmmmmmmmmmggDDD', 'LmmmmmmmmmgDDDD.', 'LmmmmmmmgD...D..', 'Dmmmmmmmg.......', 'Dmmmmmmmg.......', 'DDmmmmmmmg......', '.DDmmmmmmmg.....', '..DDmmmmmmmgg...'],
    back: HOOD.back,
  },
  // The whole head of a small robot. o screen, e lit eyes.
  robot: {
    front: ['................', '...LLLLLLLLLLm..', '.LLLLLLmmmmmmmD.', '.LLLmmmmmmmmmDD.', 'LLmmmmmmmmmmmmDD', 'LLgggggggggggggD', 'LmgooooooooooogD', 'gmgoooooooooooDg', 'gmgoeeooooeeooDg', 'gmgoeeooooeeooDg', 'gmgoooooooooooDg', 'LmgooooeeeooooDD', 'LmmgggggggggggDD', '.mmmmmmmmmmmDDD.'],
    side: ['................', '...LLLLLLLmmm...', '.LLLLLmmmmmmmmm.', '.LLmmmmmmmmmmmD.', 'LLmmmmmmmmmmmmmD', 'LmmmmmmmmmggggggD'.slice(0, 16), 'Lmmmmmmmmgoooooo', 'LmmggggmmgoooooD', 'LmgLLggDmgooeeoD', 'LmgLgggDmgooeeoD', 'LmmgggDmmgoooooD', 'DmmmDDmmmgooooeD', 'DDmmmmmmmmgggggD', '.DDDmmmmmmmmDDD.'],
    back: ['................', '...LLLLLLLLLLm..', '.LLLLLLmmmmmmmD.', '.LLLmmmmmmmmmDD.', 'LLmmmmmmmmmmmmDD', 'LmmmmmmmmmmmmmDD', 'LmmDDDDDDDDDmmDD', 'gmmmmmmmmmmmmmDg', 'gmmDDDDDDDDDmmDg', 'gmmmmmmmmmmmmmDg', 'gmmDDDDDDDDDmmDg', 'LmmmmmmmmmmmmDDD', 'LmmmmmmmmmmmmDDD', '.mmmmmmmmmmDDDD.'],
  },
}
const shades = (a, b, c) => ({ top0: a, top1: b, top2: c })
const legs = (a, b) => ({ bottom0: a, bottom1: b })
const trim = (a, b = a) => ({ accent0: a, accent1: b })

export const COSTUMES = {
  elf: {
    hat: null, ...shades('2f5a3a', '4f8f4e', '93c96a'), ...legs('5a4a34', '7a6546'), ...trim('ffe08a', 'fff0b8'), boot: '#7a5534', noScarf: true,
    pal: { g: '#3f8a4c', G: '#2c6539', l: '#a4dd74', y: '#ffe08a', o: '#d9a43c', w: '#fff6d8' },
    chest: { front: ['.wyyw.', '..ww..', 'y.yy.y', '.y..y.', 'yyyyyy'] },
    gown: { rows: 3, from: 3, to: 5, colors: ['#2f5a3a', '#5a9d55', '#a4dd74'] },
    mantle: ['#8fd06c', '#5fae58', '#3c7a44', '#ffe08a'],
    bits: {
      front: [...pair(-12, 6, ['s....', 'ss...', '.sst.', '..stt', '...tt']), { x: -8, y: 1, over: true, hat: true, rows: ['l..............l', 'gl....yyo.....lg', '.gllgyywoyglllg.', '..gGg.yo..gGg...'] }],
      side: [{ x: -8, y: 6, over: true, ink: 'T', rows: ['s......', 'ssss...', '.tssss.', '..ttss.', '....tt.'] }, { x: -9, y: 1, over: true, hat: true, rows: ['ll..............', 'ggl..........yy.', '.gGgllglggllgywo', '....gG.gG.gG.yo.'] }],
      back: [...pair(-12, 6, ['s....', 'ss...', '.sst.', '..stt', '...tt']), { x: -8, y: 1, over: true, hat: true, rows: ['l..............l', 'gl............lg', '.gllglgllglgllg.', '..gG.gG..gG.gG..'] }],
    },
  },
  assassin: {
    hat: null, ...shades('20202e', '35364a', '565a78'), ...legs('1b1b28', '2b2c3d'), ...trim('c8323f', 'ef5a5a'), boot: '#262637', noScarf: true,
    pal: { r: '#d63a46', R: '#96232f', k: '#23232f', b: '#8f97b5', B: '#5d6484' },
    hood: 'cowl', hoodPal: ['#565a78', '#383a50', '#20202e', '#c8323f'], mask: ['#2c2d3e', '#1f1f2c'],
    chest: { front: ['r....r', '.r..r.', '..rr..', '.kbbk.', 'rrrrrr'], back: ['r....r', '.r..r.', '..rr..', '.r..r.', 'rrrrrr'] },
    bits: {
      front: [{ at: 'body', x: -8, y: 4, swing: 1, rows: ['.rr', 'rrR', 'rR.', 'rR.', 'R..'] }],
      side: [{ at: 'body', x: -8, y: 0, over: true, swing: -1, when: 'idle', rows: ['..rrr', '.rrR.', 'rrR..', 'rRrR.', 'rR.R.', 'rR.rR', 'R...R'] }, { at: 'body', x: -13, y: 0, over: true, swing: -2, when: 'walk', rows: ['...rrrrr', '.rrrrRR.', 'rrRR....', 'R..rrr..', '.rrRR...', 'rR......'] }],
      back: [{ at: 'body', x: -1, y: 0, over: true, swing: 1, rows: ['rrrr', 'rRrR', 'rR.r', 'rR.rR', 'rr.rR', '.r..r', '.R..R'].map(r => r.padEnd(5, '.')) }],
    },
  },
  priest: {
    hat: null, ...shades('a9a7c4', 'e6e4f2', 'ffffff'), ...legs('8d8bb0', 'c4c2dc'), ...trim('f2bf4a', 'ffe08c'), boot: '#c9a05a', noScarf: true,
    pal: { y: '#f6c654', o: '#c98d2c', b: '#6fb6e8', B: '#3f7fc0', w: '#ffffff', v: '#d5d3e8', V: '#aeabc9' },
    chest: { front: ['yw..wy', '.ybby.', '.obBo.', '..yy..', '..yy..'], back: ['yy..yy', '..yy..', '.yyyy.', '..yy..', '..yy..'] },
    gown: { rows: 6, from: 3, to: 6, colors: ['#b7b4d2', '#f1f0fa', '#f2bf4a'], front: 'y' },
    bits: {
      front: [{ x: -9, y: 0, hat: true, swing: 1, rows: Array(15).fill('Vwvv..........vvwV').concat('.yy............yy.') },
        { x: -8, y: -4, over: true, hat: true, cap: true, rows: ['.......yy.......', '......wyyv......', '.....wwbBvv.....', '...wwwwyywvvv...', '.wwwwwwoowwwvvv.', 'yyyyyyyyyyyyyyyo'] }],
      side: [{ x: -9, y: 0, hat: true, over: true, swing: -1, rows: Array(15).fill('Vwwvv').concat('yyyy.') },
        { x: -8, y: -4, over: true, hat: true, cap: true, rows: ['.......yy.......', '......wwyy......', '.....wwwbby.....', '...wwwwwwyyvv...', '.wwwwwwwwwowvvv.', 'yyyyyyyyyyyyyyyo'] }],
      back: [{ x: -8, y: -4, over: true, hat: true, cap: true, swing: 1, rows: ['.......ww.......', '......wwvv......', '.....wwwwvv.....', '...wwwwwwwvvv...', '.wwwwwwwwwwvvvv.', 'yyyyyyyyyyyyyyyo', ...Array(12).fill('Vwwwwvwwwwvwwwvv'), '.yyyyyyyyyyyyyy.'] }],
    },
  },
  pirate: {
    hat: null, ...shades('232a52', '3a4686', '6272c0'), ...legs('5a4030', '7d5a40'), ...trim('ffcf5a', 'fff0b0'), boot: '#3a2a26',
    pal: { k: '#2a2c4c', K: '#1b1c34', l: '#4a5190', y: '#ffcf5a', w: '#fff8ea', W: '#d8cdb8', r: '#dd4b50', o: '#c98f30' },
    chest: { front: ['yw..wy', 'y.ww.y', 'y.wW.y', 'y.ww.y', 'yrrrry'] },
    gown: { rows: 3, from: 3, to: 5, colors: ['#232a52', '#3a4686', '#ffcf5a'], open: true },
    bits: {
      front: [{ x: -11, y: -4, over: true, hat: true, cap: true, rows: ['........llkk..........', '.....lllkkkkkk........', '...llkkkwwwkkkkk..rr..', '.yllkkkkwKwkkkkkkrrry.', 'yllkkkkkwwwkkkkkrrrkKy', '.yykkkkkWwWkkkkkkkkyy.', '...yyyykkkkkkkkyyyy...', '.......yyyyyyyy.......'] }],
      side: [{ x: -11, y: -4, over: true, hat: true, cap: true, rows: ['...rr...llkkk.........', '.rrrr.llkkkkkkk.......', 'rrr.rlkkkkkkkkkkk.....', '.rrrlkkkkkkkkkkkkkky..', '..yllkkkkkkkkkkkkkkky.', '...yykkkkkkkkkkkkkkkky', '.....yyyykkkkkkkkyyyy.', '.........yyyyyyyy.....'] }],
      back: [{ x: -11, y: -4, over: true, hat: true, cap: true, rows: ['........llkk..........', '.....lllkkkkkk........', '..rrlkkkkkkkkkkk......', '.yrrrkkkkkkkkkkkkkkKy.', 'yllrrrkkkkkkkkkkkkkkKy', '.yykkkkkkkkkkkkkkkkyy.', '...yyyykkkkkkkkyyyy...', '.......yyyyyyyy.......'] }],
    },
  },
  robot: {
    hat: null, ...shades('5f7787', '9db5c1', 'e0edf0'), ...legs('3f5260', '607888'), ...trim('ff9f43', 'ffc27a'), boot: '#ff9f43', noScarf: true, metal: true,
    pal: { a: '#ff9f43', A: '#c96d22', o: '#1c3040', e: '#7af5e0', E: '#36b8b2', L: '#eef6f6', m: '#aac1ca', D: '#6a8392' },
    hood: 'robot', hoodPal: ['#eef6f6', '#aac1ca', '#6a8392', '#ff9f43'],
    chest: { front: ['LLLLmm', 'LooooD', 'LoeEoD', 'LooooD', 'mmaamD'], back: ['LLLLmm', 'LaaaaD', 'LaAAaD', 'LaaaaD', 'mmmmmD'] },
    bits: {
      front: [{ x: -2, y: -5, hat: true, rows: ['.ee.', '.eE.', '..D.', '..D.', '.DD.'], over: true }], side: [{ x: -3, y: -5, hat: true, rows: ['.ee.', '.eE.', '..D.', '..D.', '.DD.'], over: true }],
      back: [{ x: -2, y: -5, hat: true, rows: ['.ee.', '.eE.', '..D.', '..D.', '.DD.'], over: true }],
    },
  },
  fox: {
    hat: null, ...shades('b8b0b4', 'f4efe8', 'ffffff'), ...legs('8e2433', 'c93a48'), ...trim('d8434f', 'f27a72'), boot: '#5a2e2e',
    pal: { f: '#f39a3e', F: '#c96a24', w: '#fff6e6', p: '#ffb9a8', r: '#d8434f', y: '#ffd35c', o: '#c98d2c' },
    chest: { front: ['r....r', '.r..r.', '..rr..', '..yy..', 'rrrrrr'], back: ['......', '..rr..', '.r..r.', '......', 'rrrrrr'] },
    gown: { rows: 5, from: 3, to: 5, colors: ['#9a2838', '#dc4a54', '#ffd9c8'] },
    bits: {
      front: [{ at: 'body', x: 4, y: 0, swing: 1, rows: ['....ww..', '...www..', '..wwff..', '.fffffF.', '.ffffFF.', 'fffffF..', 'ffffFF..', 'fffFF...', '.FF.....'] },
        ...pair(-9, -5, ['.f......', '.ff.....', 'fpff....', 'fppff...', 'fpppff..', 'ffppfff.'], { over: true, hat: true }), { x: -9, y: 2, hat: true, over: true, rows: ['.yy', 'yoy', '.yy'] }],
      side: [{ at: 'body', x: -13, y: -3, swing: -1, over: true, rows: ['.www......', 'wwwww.....', 'wwwff.....', 'wffffF....', 'fffffF....', 'ffffffF...', '.ffffffF..', '..fffffFF.', '....FFFF..'] },
        { x: -5, y: -5, over: true, hat: true, rows: ['.f......', '.ff.....', 'fpff....', 'fppff...', 'fpppff..', 'ffppfff.'] }],
      back: [...pair(-9, -5, ['.f......', '.ff.....', 'ffff....', 'fffff...', 'ffffff..', 'fffffff.'], { over: true, hat: true }),
        { at: 'body', x: -4, y: 1, swing: 1, over: true, rows: ['....ff..', '...fff..', '..ffffF.', '.fffffF.', '.fffffFF', 'ffffffFF', 'wffffwwF', '.wwwwww.', '..wwww..'] }],
    },
  },
  rabbit: {
    hat: null, ...shades('b49ac6', 'e8d6f2', 'ffffff'), ...legs('c79ab4', 'f2c8d8'), ...trim('ff9fbe', 'ffd0de'), boot: '#ffffff', noScarf: true,
    pal: { w: '#ffffff', v: '#e4dcf0', V: '#bdaed2', p: '#ffb0c8', q: '#f58bab', y: '#ffd76a' },
    hood: 'hood', hoodPal: ['#ffffff', '#f4eefa', '#c9bcdc', '#ffc4d6'],
    chest: { front: ['.pyyp.', '.p..p.', '.vwwv.', 'vwwwwv', '.vwwv.'], back: ['......', '......', '......', '.wwww.', 'wwwwwv'] },
    bits: {
      front: pair(-7, -7, ['.wwv', 'wppv', 'wppv', 'wppv', 'wppv', 'wwwv'], { over: true, hat: true }),
      side: [{ x: -7, y: -7, over: true, hat: true, rows: ['.wwv...', 'wppwv..', '.wppwv.', '.wpppv.', '..wppwv', '..wwwwv'] }, { at: 'body', x: -7, y: 3, over: true, rows: ['.ww.', 'wwwv', 'wwvv', '.vv.'] }],
      back: [...pair(-7, -7, ['.wwv', 'wwwv', 'wwwv', 'wwwv', 'wwwv', 'wwwv'], { over: true, hat: true }), { at: 'body', x: -2, y: 3, over: true, rows: ['.ww.', 'wwwv', 'wwvv', '.vv.'] }],
    },
  },
  frog: {
    hat: null, ...shades('3d7a3e', '6ab84f', 'a8e070'), ...legs('3a6a76', '4f8d9a'), ...trim('ffe066', 'fff2a8'), boot: '#ffce45', noScarf: true,
    pal: { g: '#74c456', G: '#4a9440', l: '#b4ea7c', w: '#ffffff', k: '#26323a', p: '#ff9d9d', y: '#ffd64f' },
    hood: 'hood', hoodPal: ['#a8e070', '#74c456', '#43883c', '#e6f8c0'],
    chest: { front: ['.l..l.', '..yy..', '......', '..yy..', '......'] },
    gown: { rows: 3, from: 4, to: 5, colors: ['#4a9440', '#74c456', '#e6f8c0'] },
    bits: {
      front: pair(-8, -5, ['.lgg.', 'lwwwg', 'gwkkg', 'gwkkG', '.gGG.'], { over: true, hat: true }),
      side: [{ x: -1, y: -5, over: true, hat: true, rows: ['.lgg.', 'lwwwg', 'gwkkg', 'gwkkG', '.gGG.'] }],
      back: pair(-8, -5, ['.lgg.', 'lgggg', 'ggggg', 'ggggG', '.gGG.'], { over: true, hat: true }),
    },
  },
  dragon: {
    hat: null, ...shades('8e2f35', 'd0523f', 'f58a55'), ...legs('8e2f35', 'c04a3c'), ...trim('ffd97a', 'fff0c0'), boot: '#7a2a34', noScarf: true,
    pal: { r: '#d9573f', R: '#9a333a', l: '#f8935a', y: '#ffd97a', Y: '#d99a3c', c: '#ffedc0' },
    hood: 'hood', hoodPal: ['#f8935a', '#d9573f', '#96323a', '#ffd97a'],
    chest: { front: ['.cccc.', 'cyyyyc', '.cccc.', 'cyyyyc', '.cccc.'], back: ['..yy..', '......', '..yy..', '......', '..yy..'] },
    bits: {
      front: [...pair(-9, -6, ['.c....', 'cy....', 'cyY...', '.yyY..', '.cyyY.', '..yYY.'], { over: true, hat: true }), { at: 'body', x: 4, y: 2, swing: 1, rows: ['....y.', '...rry', '...rR.', '..rrR.', 'rrrR..', 'rrR...'] }],
      side: [{ x: -4, y: -6, over: true, hat: true, rows: ['c.....', 'cy....', '.yy...', '.cyyY.', '..yyY.', '..YYY.'] }, { x: -10, y: -1, over: true, hat: true, rows: ['..yy', '.yY.', '....', 'yy..', '.yY.', '....', 'yy..', '.yY.'] },
        { at: 'body', x: -13, y: 1, swing: -1, over: true, rows: ['.y........', 'yry.......', '.rry......', '.rrry.....', '..rrrrrr..', '...rrrrrr.', '.....RRR..'] }],
      back: [...pair(-9, -6, ['.c....', 'cy....', 'cyY...', '.yyY..', '.cyyY.', '..yYY.'], { over: true, hat: true }), { x: -1, y: 0, over: true, hat: true, rows: ['.y', 'yy', 'YY', '..', '.y', 'yy', 'YY', '..', 'yy', 'YY'] },
        { at: 'body', x: -3, y: 3, swing: 1, over: true, rows: ['.rrrR.', '.ryrR.', '.rrrR.', '..ryR.', '..rrR.', '...rry', '....y.'] }],
    },
  },
  cat_hoodie: {
    hat: null, ...shades('3c4058', '5c6284', '8f97c0'), ...legs('4a3a52', '6a5474'), ...trim('ffb0c4', 'ffd6e0'), boot: '#f4efe8', noScarf: true,
    pal: { m: '#5f668a', L: '#8f97c0', D: '#3c4058', p: '#ffb0c4', w: '#fff6ee' },
    hood: 'hood', hoodPal: ['#8f97c0', '#5f668a', '#3c4058', '#fff0e4'],
    chest: { front: ['.w..w.', '.w..w.', '..pp..', '.pppp.', '.p..p.'], back: ['......', '.p.p..', '..ppp.', '.pppp.', '..pp..'] },
    bits: {
      front: [...pair(-9, -5, ['.L.....', 'LpL....', 'LppL...', 'LpppL..', 'mppmmm.'], { over: true, hat: true }), { at: 'body', x: 4, y: 0, swing: 1, rows: ['...mm', '...mD', '....m', '...mD', '..mm.', 'mmD..'] }],
      side: [{ x: -4, y: -5, over: true, hat: true, rows: ['.L.....', 'LpL....', 'LppL...', 'LpppL..', 'mppmmm.'] }, { at: 'body', x: -13, y: -2, swing: -1, over: true, rows: ['.mm.......', 'mmD.......', 'mD........', 'mm........', '.mmm......', '..mmmmmm..', '....DDDD..'] }],
      back: [...pair(-9, -5, ['.L.....', 'LmL....', 'LmmL...', 'LmmmL..', 'mmmmmm.'], { over: true, hat: true }), { at: 'body', x: 0, y: 1, swing: 1, over: true, rows: ['...mm', '...mD', '..mD.', '.mD..', '.mD..', 'mm...'] }],
    },
  },
  snow: {
    hat: null, ...shades('5f86b4', '9cc4e4', 'dcf1ff'), ...legs('4a5a86', '6478aa'), ...trim('ffffff', 'ffffff'), boot: '#f6f4ee', noScarf: true,
    pal: { w: '#ffffff', W: '#d3e2ee', b: '#7fb2dc', y: '#ffd76a' },
    hood: 'hood', hoodPal: ['#dcf1ff', '#a6cdea', '#6d96c2', '#ffffff'],
    gown: { rows: 5, from: 4, to: 6, colors: ['#7aa6d0', '#a6cdea', '#ffffff'], sparkle: '#f4fbff' },
    mantle: ['#ffffff', '#ffffff', '#d3e2ee', '#d3e2ee'],
    chest: { front: ['..ww..', '..Ww..', '..ww..', '..Ww..', '..ww..'] },
    bits: {
      front: [{ x: -2, y: -5, over: true, hat: true, rows: ['.www', 'wwwW', 'wwWW', '.WW.'] }, { at: 'body', x: -3, y: 2, over: true, rows: ['wW..wW', 'WW..WW'] }],
      side: [{ x: -8, y: -4, over: true, hat: true, rows: ['.www', 'wwwW', 'wwWW', '.WW.'] }], back: [{ x: -2, y: -5, over: true, hat: true, rows: ['.www', 'wwwW', 'wwWW', '.WW.'] }],
    },
  },
  star_gown: {
    hat: null, ...shades('2f2f74', '4a4fae', '8a96ea'), ...legs('2f2f74', '4a4fae'), ...trim('ffe28a', 'fff4c4'), boot: '#ffe28a', noScarf: true, bareArms: true,
    pal: { y: '#ffe28a', o: '#d9a43c', w: '#ffffff', b: '#8fd4ff', p: '#c9b0ff' },
    chest: { front: ['ss..ss', 'pysyyp', '.pyyp.', '..pp..', 'yyyyyy'], back: ['ssssss', 'pp..pp', '.p..p.', '..yy..', 'yyyyyy'] },
    gown: { rows: 6, from: 3, to: 8, colors: ['#33337c', '#5560c4', '#c9b0ff'], sparkle: '#fff4c4', overskirt: '#7f8cec' },
    bits: {
      front: [{ x: -6, y: -3, over: true, hat: true, rows: ['.....yy.....', '.y..ywwy..y.', 'yby.ybby.yby', '.yyyyyyyyyy.'] }, { at: 'body', x: 5, y: 2, rows: ['yy', 'yo'] }],
      side: [{ x: -4, y: -3, over: true, hat: true, rows: ['.......yy.', '..y...ywwy', '.yby..ybby', 'yyyyyyyyyy'] }, { at: 'body', x: -8, y: 3, over: true, swing: -1, rows: ['..yy.', 'yyoyy', '.yyy.', 'yy.yy', 'y...y'] }],
      back: [{ x: -6, y: -3, over: true, hat: true, rows: ['............', '.y..y..y..y.', 'yyy.yyyy.yyy', '.yyyyyyyyyy.'] }, { at: 'body', x: -5, y: 3, over: true, rows: ['yyy....yyy', 'yoyyooyyoy', 'yyyyooyyyy', '..yy..yy..', '.yy....yy.'] }],
    },
  },
  peach_robe: {
    hat: null, ...shades('c8788e', 'f7b9c4', 'fff0ee'), ...legs('6fae9c', '9fd8c2'), ...trim('ffffff', 'fff2ea'), boot: '#d86a80', noScarf: true,
    pal: { p: '#ff9db4', q: '#e8688a', w: '#fff6f2', g: '#66ad92', y: '#ffe08a', c: '#bfeede', C: '#86cdb8' },
    chest: { front: ['w....w', '.w..w.', '..ww..', 'gggggg', '..yy..'], back: ['......', '......', '......', 'gggggg', '......'] },
    gown: { rows: 6, from: 4, to: 7, colors: ['#74bba4', '#a9e0cc', '#ff9db4'], front: 'w', sparkle: '#ffd0da' },
    wideSleeves: '#fff0ee',
    bits: {
      front: [{ x: -9, y: 0, over: true, hat: true, rows: ['.pp.pp', 'pwppwp', '.pyyp.', 'pwpqwp', '.qq.qq'] }, { x: -8, y: 5, over: true, hat: true, swing: 1, rows: ['.y', 'p.', '.y', 'p.', 'q.'] }, ...pair(-11, 20 - 9, ['..cc', '.cC.', 'cc..', 'cC..', '.cc.', '.cC.', '..cc', '..c.'])],
      side: [{ x: -4, y: 1, over: true, hat: true, rows: ['.pp.pp', 'pwppwp', '.pyyp.', 'pwpqwp', '.qq.qq'] }, { at: 'body', x: -9, y: 0, over: true, swing: -1, when: 'idle', rows: ['..ccc', '.ccC.', '.cC..', 'cc...', 'cC...', '.cc..', '.cC..', 'cc...'] }, { at: 'body', x: -13, y: 0, over: true, swing: -2, when: 'walk', rows: ['....cccc', '..cccC..', '.ccC....', '.cc.....', '..cc....', '..cC....', '.cc.....', '.c......'] }],
      back: [{ x: 3, y: 0, over: true, hat: true, rows: ['.pp.pp', 'pwppwp', '.pyyp.', 'pwpqwp', '.qq.qq'] }, { at: 'body', x: -7, y: 0, over: true, swing: 1, rows: ['cccccccccccccc', 'cC..........Cc', 'cC..........Cc', '.cc........cc.', '.cC........Cc.', 'cc..........cc', 'c............c'] }],
    },
  },
  prince: {
    hat: null, ...shades('b7b6c8', 'f2f1f6', 'ffffff'), ...legs('2c3a68', '41549a'), ...trim('f4c14e', 'ffe49a'), boot: '#33324a', noScarf: true,
    pal: { y: '#f8c955', o: '#c98d2c', b: '#3f63b8', B: '#2c458a', r: '#e2485c', w: '#ffffff' },
    chest: { front: ['bbwwbb', 'yb..by', '.yrby.', 'y.oy.y', '.y..y.'], back: ['bbbbbb', '......', '..yy..', '..yy..', '......'] },
    gown: { rows: 3, from: 3, to: 5, colors: ['#c5c4d6', '#f2f1f6', '#f4c14e'], open: true },
    bits: {
      front: [...pair(-8, 0, ['.yyy', 'yyyo', 'o.o.'], { at: 'body', over: true }), { x: -5, y: -4, over: true, hat: true, rows: ['y...yy...y', 'yy.yrry.yy', 'yoyyyyyyoy', '.oooooooo.'] }],
      side: [{ at: 'body', x: -3, y: 0, over: true, rows: ['.yyy', 'yyyo', 'o.o.'] }, { x: -4, y: -4, over: true, hat: true, rows: ['y..y...y.', 'yy.yy.yry', 'yoyyyyyyy', '.oooooooo'] }],
      back: [...pair(-8, 0, ['.yyy', 'yyyo', 'o.o.'], { at: 'body', over: true }), { x: -5, y: -4, over: true, hat: true, rows: ['y...yy...y', 'yy.yyyy.yy', 'yoyyyyyyoy', '.oooooooo.'] }],
    },
  },
}
