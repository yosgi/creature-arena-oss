import * as field from './field.js'
const RESOLUTION = 2
// Native pixel coordinates. Faces use the project's eight-row animation layout.
const board = document.querySelector('#world'),
  ctx = board.getContext('2d')
const labels = document.createElement('canvas')
labels.style.cssText = 'position:absolute;inset:0;pointer-events:none;width:100%;height:100%'
board.after(labels)
const ink = labels.getContext('2d')
let c = ctx,
  W,
  H,
  t,
  tiles,
  meta,
  terrain,
  mapleTerrain,
  cam = [0, 0],
  zoom = 1,
  imgs = {},
  actors = []
const rnd = (n) => {
  const v = Math.sin(n * 258.32 + 15) * 732.44
  return v - Math.floor(v)
}
const floor = Math.floor,
  sin = Math.sin,
  mod = (v, n) => ((v % n) + n) % n
function rect(x, y, w, h, col) {
  c.fillStyle = col
  c.fillRect(floor(x), floor(y), Math.ceil(w), Math.ceil(h))
}
function oval(x, y, w, h, col) {
  c.fillStyle = col
  c.beginPath()
  c.ellipse(x, y, w, h, 0, 0, 7)
  c.fill()
}
function line(x, y, X, Y, col, w = 1) {
  c.lineWidth = w
  c.strokeStyle = col
  c.beginPath()
  c.moveTo(x, y)
  c.lineTo(X, Y)
  c.stroke()
}
function glow(x, y, r, color) {
  const g = c.createRadialGradient(x, y, 0, x, y, r)
  g.addColorStop(0, color)
  g.addColorStop(1, color.slice(0, 7) + '00')
  rect(x - r, y - r, r * 2, r * 2, g)
}
function text(s, x, y, size = 8, color = 'white') {
  const m = c.getTransform(),
    a = (x + m.e / RESOLUTION) * zoom,
    b = (y + m.f / RESOLUTION) * zoom
  const font = Math.min(size * zoom, size * 1.95)
  ink.font = 'bold ' + font + 'px system-ui,sans-serif'
  ink.textAlign = 'center'
  ink.lineJoin = 'round'
  ink.lineWidth = 3
  ink.strokeStyle = '#172735d9'
  ink.strokeText(s, a, b, Math.min(110, zoom * 52))
  ink.fillStyle = color
  ink.fillText(s, a, b, Math.min(110, zoom * 52))
}
// Transparent margins vary considerably between families. Anchor to the actual feet.
function measure(img, w, h) {
  const canvas = document.createElement('canvas')
  canvas.width = w
  canvas.height = h
  const g = canvas.getContext('2d')
  g.drawImage(img, 0, 0)
  const pixels = g.getImageData(0, 0, w, h).data
  let l = w,
    r = 0,
    u = h,
    b = 0
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++)
      if (pixels[(y * w + x) * 4 + 3] > 100) {
        l = Math.min(l, x)
        r = Math.max(r, x)
        u = Math.min(u, y)
        b = Math.max(b, y)
      }
  return { width: r - l + 1, height: b - u + 1, bottom: b + 1, mid: (r + l + 1) / 2 }
}
// 闪光配色每张精灵表只烘焙一次：逐帧用 c.filter 一次要 2–3 ms。
const shinyCache = new Map()
function shinySheet(key) {
  let im = shinyCache.get(key)
  if (im) return im
  const src = imgs[key]
  if (!src?.bounds) return null
  im = document.createElement('canvas')
  im.width = src.width
  im.height = src.height
  const g = im.getContext('2d')
  g.filter = 'hue-rotate(110deg) saturate(1.45)'
  g.drawImage(src, 0, 0)
  im.bounds = src.bounds
  shinyCache.set(key, im)
  return im
}
// 随行精灵的素材有些帧在透明画布上移动了数个像素。逐帧对齐中心和底部，
// 让走路、转向和待机都围绕同一个世界坐标，而不是沿着素材的空白边缘跳动。
const spriteAnchors = new Map()
function stableSpriteAnchor(key,w,h,n,frame,row) {
  if(!spriteAnchors.has(key)){
    const src=imgs[key], canvas=document.createElement('canvas')
    canvas.width=src.width;canvas.height=src.height
    const g=canvas.getContext('2d')
    g.drawImage(src,0,0)
    const pixels=g.getImageData(0,0,src.width,src.height).data
    const anchors=[]
    for(let r=0;r<Math.floor(src.height/h);r++)for(let k=0;k<n;k++){
      let left=w,right=-1,bottom=-1
      for(let y=0;y<h;y++)for(let x=0;x<w;x++){
        if(pixels[((r*h+y)*src.width+k*w+x)*4+3]<=100)continue
        left=Math.min(left,x);right=Math.max(right,x);bottom=Math.max(bottom,y)
      }
      anchors.push(bottom<0?src.bounds:{mid:(left+right+1)/2,bottom:bottom+1})
    }
    spriteAnchors.set(key,anchors)
  }
  return spriteAnchors.get(key)[row*n+frame]||imgs[key].bounds
}
function sprite(id, x, y, face = 0, anim = 'Idle', scale = 1, phase = t, shiny = false, stable = false) {
  const key = id + anim,
    im = shiny ? shinySheet(key) : imgs[key]
  if (!im?.bounds) return
  const [w, h, n] = meta.sprites[key],
    k = floor(phase * (anim === 'Idle' ? 6 : 10)) % n
  const row=mod(8-face,8)
  const {bottom,mid}=stable?stableSpriteAnchor(key,w,h,n,k,row):im.bounds
  const {width}=im.bounds
  if (!silhouette) oval(x, y, Math.min(10, width * 0.42) * scale, 2.4 * scale, '#18273950')
  c.drawImage(
    im,
    k * w,
    row * h,
    w,
    h,
    Math.round(x - mid * scale),
    Math.round(y - bottom * scale),
    Math.round(w * scale),
    Math.round(h * scale),
  )
}
// LimeZu, Modern Interiors Free v2.2 (non-commercial). Each direction has six
// frames. The second row of each base is its moving animation.
const framesPerDirection = 6
const trainerSheets = []
const travellerLooks = [
  // The first four outfits add travel gear to the four stock characters.
  // The remaining four player slots keep the artist's original palettes.
  {
    base: 0,
    hat: 'cap',
    palette: {
      '959d58': 'a36958',
      687253: '80504b',
      '5f694a': '65414a',
      '5d6043': '513848',
      '805e8e': 'be4146',
      '9f74a8': 'f56b57',
    },
  },
  {
    base: 1,
    hat: 'beret',
    palette: {
      ba8d5e: '965364',
      957350: '734556',
      '8d7051': '624055',
      '8a6552': '51374a',
      a85377: '26888b',
      b95d72: '56d0bb',
      b35e3f: '526588',
      c78c59: '7485ab',
      ab4a36: 'af5a53',
    },
  },
  {
    base: 2,
    hat: 'phones',
    palette: {
      '716b6e': '5776a8',
      '5d585f': '3d5382',
      555157: '354369',
      c2b8d5: '4f83e2',
      d8d0e0: '88bffc',
    },
  },
  {
    base: 3,
    hat: 'bow',
    palette: {
      ba8d5e: 'ffbb6a',
      957350: 'd57c48',
      '8d7051': 'bd5b41',
      '8a6552': '9e4842',
      a2394b: 'ab4466',
      ae4a52: 'e36d92',
      '6f494d': '8b415b',
      '5a444a': '694158',
      '8b8bab': 'f4c785',
      '9da3b7': 'fff7d2',
    },
  },
  { base: 0 },
  { base: 1 },
  { base: 2 },
  { base: 3 },
  // IDs 8 and 9 are reserved for the professor and the shipwright.
  {
    base: 2,
    hat: 'glasses',
    palette: {
      '716b6e': 'fff4d9',
      '5d585f': 'd5c3b9',
      555157: 'ab9294',
      '6c6e85': 'a9babb',
      c2b8d5: 'ecedd6',
      d8d0e0: 'fff7de',
    },
  },
  {
    base: 1,
    hat: 'bun',
    palette: {
      ba8d5e: 'f4e3d1',
      957350: 'c9babb',
      '8d7051': 'ab99aa',
      '8a6552': '93859c',
      a85377: '346067',
      b95d72: '669692',
      c78c59: '6b6688',
      b35e3f: '5a5571',
      ab4a36: '8b4b47',
    },
  },
  // Stationmaster.
  {
    base: 3, hat: 'conductor',
    palette: {ba8d5e:'a96040',957350:'763c37','8d7051':'643438',a2394b:'183e53',ae4a52:'255875',
      '6f494d':'25334c','5a444a':'202836','8b8bab':'d29247','9da3b7':'ffe89d'},
  },
  {base:3,hat:'bow',palette:{a2394b:'437657',ae4a52:'54976e','6f494d':'315648'}},
  {base:0,hat:'mail',palette:{'959d58':'418b97','687253':'296278'}},
  {base:1,hat:'bun',palette:{a85377:'845369',b95d72:'bd798b'}},
]

// Small accessories in local head coordinates. Side frames face right before mirroring.
function gear(g, style, direction) {
  const side = direction === 0 || direction === 2,
    back = direction === 1
  if (direction === 2) g.scale(-1, 1)
  const paint = (x, y, rows, colors) => {
    const palette = ['', '#393348', ...colors]
    rows.forEach((row, j) => {
      for (let i = 0; i < row.length; i++) {
        if (row[i] === '.') continue
        g.fillStyle = palette[Number(row[i])]
        g.fillRect(x + i, y + j, 1, 1)
      }
    })
  }
  if (style === 'conductor') {
    paint(-8, -2, ['..111111111111..','.13333333333331.','1333333443333331','1222222442222221',
      '1444444444444441','.11111111111111.'], ['#15354a','#356078','#ffca59'])
    if (!back) paint(side ? 2 : -6, 4, ['122222222221','111111111111'], ['#1a384e'])
  } else if (style === 'cap' || style === 'mail') {
    const capColors = style === 'mail' ? ['#1d5262','#32868b','#6ac4b7','#ffe1a1'] : ['#ac3946', '#ed5548', '#ff8861', '#fff1c6']
    paint(
      -8,
      -2,
      [
        '.....111111.....',
        '...1144433311...',
        '..144433333331..',
        '.14333333333321.',
        '.13333333333321.',
        '1333333333333221',
        '1222222222222221',
        '.11111111111111.',
      ],
      capColors,
    )
    if (back) paint(-3, 3, ['.1111.', '155551', '111111'], capColors)
    else {
      paint(side ? 2 : -2, 0, ['.55.', '5555', '5555', '.55.'], capColors)
      paint(
        side ? 0 : -7,
        4,
        [
          side ? '..1111111.' : '.111111111111.',
          side ? '1333333331' : '13333333333331',
          side ? '122222211.' : '12222222222221',
          side ? '.111111...' : '.111111111111.',
        ],
        capColors,
      )
    }
  } else if (style === 'beret') {
    paint(
      -9,
      -2,
      [
        '.......1111.......',
        '....1113443111....',
        '..11444433333311..',
        '.1444333333333321.',
        '143333333333333321',
        '133333333333332221',
        '.1222222222222111.',
        '..111111111111....',
      ],
      ['#206678', '#31a7a5', '#6ee3c3'],
    )
    paint(
      back ? 3 : -7,
      1,
      ['..2..', '.232.', '23432', '.232.', '..2..'],
      ['#fff2c5', '#ffdd87', '#fba038'],
    )
  } else if (style === 'phones') {
    paint(
      -7,
      -1,
      [
        '....111111....',
        '..1133333311..',
        '.133111111331.',
        '131........131',
        '12..........21',
        '12..........21',
        '12..........21',
        '12..........21',
      ],
      ['#4a4e69', '#9bbce8'],
    )
    for (const x of side ? [-4] : [-9, 5])
      paint(x, 6, ['.11.', '1331', '1431', '1221', '.11.'], ['#c37232', '#ffb02e', '#fff281'])
  } else if (style === 'bucket') {
    paint(-9, -2, ['....1111111111....', '...144433333331...', '...133333333331...', '..11222222222211..',
      '.1333333333333331.', '122222222222222221', '.1111111111111111.'], ['#a8770f', '#efbf2e', '#ffe680'])
  } else if (style === 'toque') {
    paint(-7, -8, ['...11111111...', '..1444433331..', '.144333333331.', '.133333333331.', '..1333333331..',
      '..1333333331..', '..1222222221..', '..1111111111..'], ['#c6bfb1', '#f6f3ea', '#ffffff'])
  } else if (style === 'wizard') {
    paint(-9, -13, ['.........11.......', '........1431......', '.......14331......', '.......13331......',
      '......133331......', '......1333331.....', '.....13353331.....', '.....133333331....', '....1333333331....',
      '....13333333331...', '...122222222221...', '.111111111111111..', '12222222222222221.', '.111111111111111..'],
      ['#2a1c45', '#55388f', '#8a66cc', '#ffd75a'])
  } else if (style === 'pith') {
    paint(-8, -3, ['.....111111.....', '...1144433311...', '..144333333331..', '.13333333333331.', '.12222222222221.',
      '1111111111111111', '1555555555555551', '.11111111111111.'], ['#7d6a3e', '#cdb479', '#efe0a8', '#5f4b2e'])
  } else if (style === 'helmet') {
    paint(-8, -6, ['......1111......', '.....155551.....', '....15555551....', '...1111111111...', '..144433333331..',
      '.14333333333321.', '.13333333333321.', '.13333333333221.', '.12222222222221.'],
      ['#566070', '#a9b3c2', '#e6edf5', '#d8403a'])
    if (!back) paint(-8, 3, ['.12..........21.', '.12..........21.', '..1..........1..'], ['#566070'])
  } else if (style === 'flower') {
    paint(back ? -3 : side ? -5 : 2, 0, ['.2.2.', '23432', '.242.', '23432', '.2.2.'], ['#e85a8a', '#ffc0d4', '#ffe680'])
  } else if (style === 'visor') {
    const capColors = ['#c9c4b8', '#f4f1e8', '#ffffff', '#e0393f']
    paint(-8, -2, ['.....111111.....', '...1144433311...', '..144433333331..', '.14333333333321.', '.13333333333321.',
      '1333333333333221', '1555555555555551', '.11111111111111.'], capColors)
    if (!back)
      paint(side ? 0 : -7, 4, [side ? '..1111111.' : '.111111111111.', side ? '1555555551' : '15555555555551',
        side ? '122222211.' : '12222222222221', side ? '.111111...' : '.111111111111.'], capColors)
  } else if (style === 'bow') {
    paint(
      back ? 0 : -8,
      -1,
      ['.11...11.', '1431.1341', '143323341', '133323331', '122111221', '.11...11.'],
      ['#9a3f68', '#e96486', '#ffcc9b'],
    )
  } else if (style === 'glasses' && direction === 3) {
    paint(-6, 8, ['.1111..1111.', '1....11....1', '1....11....1', '1....11....1', '.1111..1111.'], [])
  } else if (style === 'bun') {
    paint(
      -4,
      -4,
      ['..1111..', '.144431.', '14333331', '13333331', '.122221.', '..3333..'],
      ['#805669', '#c9babb', '#f4e3d1'],
    )
  }
}

// 换色规则：[原色, 新色, 起始行, 结束行]。行号是一帧 32 行里的第几行（裤子和头发同色时按行分开）。
function rulesOf(palette) {
  return Object.entries(palette || {}).map(([src, dest]) => [parseInt(src, 16), parseInt(dest, 16), 0, 32])
}
let trainerAtlasImage = null
function buildSheet({ base, hat, rules }) {
  const sheet = document.createElement('canvas')
  sheet.width = 24 * 24
  sheet.height = 64
  const g = sheet.getContext('2d')
  for (let col = 0; col < 24; col++)
    g.drawImage(trainerAtlasImage, col * 16, base * 64, 16, 64, col * 24 + 4, 0, 16, 64)
  if (rules.length) {
    // Apply the outfit once at load. A frame is a single drawImage during play.
    const pixels = g.getImageData(0, 0, sheet.width, sheet.height)
    const data = pixels.data
    for (let i = 0; i < data.length; i += 4) {
      if (!data[i + 3]) continue
      const color = (data[i] << 16) | (data[i + 1] << 8) | data[i + 2]
      const row = floor(i / 4 / sheet.width) % 32
      const rule = rules.find(([src, , from, to]) => src === color && row >= from && row < to)
      if (!rule) continue
      data[i] = rule[1] >> 16
      data[i + 1] = (rule[1] >> 8) & 255
      data[i + 2] = rule[1] & 255
    }
    g.putImageData(pixels, 0, 0)
    // Align each accessory with the original bob, including the reverse phase on front steps.
    if (hat)
      for (let row = 0; row < 2; row++)
        for (let col = 0; col < 24; col++) {
          const x = col * 24 + 12,
            y = row * 32
          let top = y
          while (top < y + 32 && !data[4 * (top * sheet.width + x) + 3]) top++
          g.save()
          g.translate(x, top)
          gear(g, hat, floor(col / framesPerDirection))
          g.restore()
        }
  }
  return sheet
}
async function loadTrainers() {
  const atlas = new Image()
  atlas.src = trainerAtlas
  await atlas.decode()
  trainerAtlasImage = atlas
  for (const { base, hat, palette } of travellerLooks) trainerSheets.push(buildSheet({ base, hat, rules: rulesOf(palette) }))
}

// ---- 服装（商店里买的衣服）----
// 四个底图人物的衣服各用哪几种颜色：[原色, 角色, 起始行, 结束行]。角色 top0/1/2 = 上衣暗/中/亮，
// bottom0/1 = 裤子暗/亮，accent0/1 = 领口、领带一类的点缀。底图 0 的裤子和头发同色，按行区分。
const CLOTHES = [
  [['805e8e', 'top0', 0, 30], ['9f74a8', 'top2', 0, 30], ['687253', 'bottom1', 27, 30], ['5f694a', 'bottom0', 27, 30], ['5d6043', 'bottom0', 27, 30]],
  [['a85377', 'top0'], ['b95d72', 'top2'], ['c78c59', 'bottom1'], ['b35e3f', 'bottom0']],
  [['6c6e85', 'top0', 0, 28], ['c2b8d5', 'top1'], ['d8d0e0', 'top2']],
  [['a2394b', 'top0'], ['6f494d', 'top0'], ['5a444a', 'top0', 0, 28], ['ae4a52', 'top1'], ['8b8bab', 'accent0'], ['9da3b7', 'accent1'],
    ['787d93', 'bottom0'], ['8091a5', 'bottom1']],
]
// 键名和服务端 shop.OUTFITS 一致。帽子在 gear() 里画。
const OUTFIT_LOOKS = {
  trainer: { hat: 'visor', top0: 'a42c3a', top1: 'd8434a', top2: 'f2564c', bottom0: '2c3b62', bottom1: '3c5288', accent0: 'e9e3d4', accent1: 'ffffff' },
  fisher: { hat: 'bucket', top0: 'c2841a', top1: 'e6b229', top2: 'ffd84a', bottom0: '28465a', bottom1: '386076', accent0: 'fff09a', accent1: 'fff8cf' },
  baker: { hat: 'toque', top0: 'bdb6aa', top1: 'e6e1d6', top2: 'fbf8f0', bottom0: '664636', bottom1: '7d5d48', accent0: 'e0a249', accent1: 'f4c67c' },
  wizard: { hat: 'wizard', top0: '35225a', top1: '52358a', top2: '7550b4', bottom0: '2a1c45', bottom1: '3a2862', accent0: 'f5c94a', accent1: 'fff0a6' },
  explorer: { hat: 'pith', top0: '857042', top1: 'ad9459', top2: 'cbb27a', bottom0: '5a472c', bottom1: '725e3b', accent0: '5c874a', accent1: '7fac5f' },
  knight: { hat: 'helmet', top0: '6f7888', top1: 'a6b0bf', top2: 'd8e0ea', bottom0: '474e5c', bottom1: '5f6878', accent0: 'c43f3a', accent1: 'e8665a' },
  festival: { hat: 'flower', top0: '212d66', top1: '314597', top2: '4b66c2', bottom0: '212d66', bottom1: '314597', accent0: 'ee7aa0', accent1: 'ffc2d6' },
}
Object.assign(OUTFIT_LOOKS, {
  rose_dress: {hat:'flower', top0:'923e65',top1:'dc6793',top2:'f5a7c2',bottom0:'923e65',bottom1:'dc6793',accent0:'fff1dc',accent1:'fff7eb',skirt:['#923e65','#e77fa5','#fff1dc']},
  blue_dress: {hat:'bow',top0:'364985',top1:'5884c8',top2:'a4d3ef',bottom0:'364985',bottom1:'5884c8',accent0:'cce6ff',accent1:'f5fbff',skirt:['#263d72','#70a1e0','#d9f1ff']},
  green_dress: {hat:'flower',top0:'36634c',top1:'6a9e65',top2:'bada8a',bottom0:'36634c',bottom1:'6a9e65',accent0:'e5ed9d',accent1:'f5f2b2',skirt:['#396449','#83ae6b','#dced9c']},
  purple_dress: {hat:'bow',top0:'55336b',top1:'8b61ac',top2:'c6a2de',bottom0:'55336b',bottom1:'8b61ac',accent0:'f0b7e2',accent1:'fff0f5',skirt:['#4e315e','#9e71bc','#efd1ed']},
  gold_armor: {hat:'helmet',top0:'8a5b27',top1:'ce9c43',top2:'ffe2a0',bottom0:'795021',bottom1:'c19343',accent0:'9f4147',accent1:'ed7867'},
})
const dressedIds = new Map()
// 玩家外观（0–7）穿上某套衣服后的精灵图编号。第一次用到时生成，之后直接取缓存。没有这套衣服就是原本的样子。
export function dressed(look, outfit, accessories = {}) {
  const style = OUTFIT_LOOKS[outfit]
  if (!trainerAtlasImage || !Number.isInteger(look) || look < 0 || look > 7) return look
  if (!style) return Object.keys(accessories || {}).length ? {id:look,accessories} : look
  const key = look + ':' + outfit
  if (!dressedIds.has(key)) {
    const own = travellerLooks[look]
    // 衣服的颜色排在前面先匹配；头发、皮肤沿用玩家自己的配色。
    const rules = CLOTHES[own.base].map(([src, role, from = 0, to = 32]) => [parseInt(src, 16), parseInt(style[role], 16), from, to])
    trainerSheets.push(buildSheet({ base: own.base, hat: style.hat, rules: [...rules, ...rulesOf(own.palette)] }))
    dressedIds.set(key, trainerSheets.length - 1)
  }
  const id=dressedIds.get(key)
  return style.skirt || Object.keys(accessories || {}).length ? {id,accessories,skirt:style.skirt} : id
}

// 小型像素饰品跟随人物姿态绘制；翅膀先画，手持和头饰后画。
function costumeLayer(g, costume, direction, layer, bob, headY= -25) {
  if (!costume || typeof costume !== 'object') return
  const {accessories:a={},skirt}=costume
  const rect=(x,y,w,h,color)=>{g.fillStyle=color;g.fillRect(x,y,w,h)}
  const pixels=(x,y,rows,colors)=>{
    rows.forEach((row,j)=>[...row].forEach((n,i)=>{if(n!=='.')rect(x+i,y+j,1,1,colors[Number(n)])}))
  }
  g.save()
  g.translate(0,bob)
  if(direction===2)g.scale(-1,1)
  if(layer==='back'){
    if(a.back==='red_cape' && direction!==1){
      pixels(-8,-17,['..000000000000..','.01111111111110.','0111111111111110','0111111111111110','0112121212121110','0112121212121110','0112121212121110','0112121212121110','0112121212121110','.00000000000000.'],['#542936','#b7384f','#e5696c'])
    }else if(a.back && a.back!=='red_cape'){
      const colors=a.back==='angel_wings'?['#7f91a9','#f8f5e5','#b9d5e6']:a.back==='bat_wings'?['#33243f','#674878','#aa769e']:['#744c90','#e5a8e6','#a6d7ed']
      const wing=a.back==='bat_wings'?['.......00.','.....00110','...0011110','.001111110','0112111110','0111211110','0111111110','0100010100','00...00..0']:['...000....','..01110...','.0112110..','01122110..','011221110.','.011211110','..01122110','...0111110','....01110.','.....000..']
      for(const side of [-1,1]){
        g.save();g.scale(side,1);pixels(6,-22,wing,colors);g.restore()
      }
    }
  }else{
    if(skirt){
      pixels(-7,-11,['...0000000...','..011111110..','.01111111110.','0112111211110','0112111211110','0222222222220','.00000000000.'],skirt)
    }
    if(a.back==='red_cape' && direction===1){
      pixels(-7,-16,['..00000000..','.0111111110.','011111111110','011212121110','011212121110','011212121110','011212121110','011212121110','011111111110','.0000000000.'],['#542936','#b7384f','#e5696c'])
    }
    if(a.hand==='silver_sword'||a.hand==='wood_sword'){
      const blade=a.hand==='silver_sword'?'#d9f1f6':'#c28b57'
      rect(8,-23,3,13,'#3e3546');rect(9,-23,1,11,blade);rect(6,-12,7,2,'#d9ad58');rect(9,-10,1,4,'#6b473d')
    }else if(a.hand==='star_wand'||a.hand==='moon_wand'){
      rect(9,-20,2,15,'#734e96');rect(9,-19,1,13,'#f2c8f0')
      const star=a.hand==='star_wand'
      pixels(6,-26,star?['...0...','..010..','0011100','.01110.','..101..','.0...0.']:['..000.','.01110','01110.','0110..','.01110','..000.'],star?['#926b37','#ffdc69']:['#58658a','#d9e7ff'])
    }
    if(a.offhand){
      const colors=a.offhand==='round_shield'?['#524134','#a77a4d','#e1c49c']:['#514631','#3971a6','#f3d47c']
      pixels(-13,-15,['..0000..','.011110.','01122110','01122110','01111110','.011110.','..0110..','...00...'],colors)
    }
    if(a.head==='gold_crown')pixels(-4,headY-bob-4,['0...0...0','10.010.01','111111111','122212221','000000000'],['#8c6236','#ffe484','#e9717b'])
    if(a.head==='flower_crown')pixels(-6,headY-bob-1,['..020020020..','.021021021020','..000000000..'],['#47754f','#ffdb86','#f6a5c0'])
    if(a.head==='cat_ears')pixels(-7,headY-bob-4,['.0...........0.','010.........010','0110.......0110','00000.....00000'],['#403747','#f3a5bb'])
    if(a.head==='heart_glasses'&&direction!==1)pixels(-7,headY-bob+6,['.00.00...00.00.','011011000110110','.0110.....0110.','..00.......00..'],['#993c66','#f6aabe'])
  }
  g.restore()
}
const trainerHeadRows=new Map()
function trainerHeadRow(id,col,walking) {
  if(!trainerHeadRows.has(id)){
    const sheet=trainerSheets[id], data=sheet.getContext('2d').getImageData(0,0,sheet.width,sheet.height).data
    const rows=[]
    for(let row=0;row<2;row++)for(let n=0;n<24;n++){
      let top=0
      while(top<31&&!data[4*((row*32+top)*sheet.width+n*24+12)+3])top++
      rows.push(top-32)
    }
    trainerHeadRows.set(id,rows)
  }
  return trainerHeadRows.get(id)[col+(walking?24:0)]
}
function trainerSprite(g, id, x, y, face = 0, phase = null, time = 0, scale = 1) {
  // Direction order in the sheets: right, up, left, down. Diagonals retain
  // sideways steps, while the room still accepts all eight movement directions.
  const direction = [3, 2, 2, 2, 1, 0, 0, 0][face]
  const costume=id
  if(typeof id==='object')id=id.id
  const frame = floor(phase ?? (time ? time * 4 + id * 1.5 : 0)) % framesPerDirection
  const col = direction * framesPerDirection + frame
  const w = 24 * scale,
    h = 32 * scale
  g.save()
  g.translate(Math.round(x*2)/2,Math.round(y*2)/2)
  g.scale(scale,scale)
  const bob=phase===null?0:-(frame%3===1?1:0)
  costumeLayer(g,costume,direction,'back',bob)
  g.restore()
  g.drawImage(
    trainerSheets[id],
    col * 24,
    phase === null ? 0 : 32,
    24,
    32,
    Math.round(x * 2) / 2 - w / 2,
    Math.round(y * 2) / 2 - h,
    w,
    h,
  )
  g.save()
  g.translate(Math.round(x*2)/2,Math.round(y*2)/2)
  g.scale(scale,scale)
  costumeLayer(g,costume,direction,'front',bob,typeof costume==='object' && costume.accessories?.head ? trainerHeadRow(id,col,phase!==null) : -25)
  g.restore()
}

function hero(id, x, y, face = 0, phase = null, scale = 1) {
  if (!silhouette) oval(x, y, 6.5 * scale, 1.9 * scale, '#14263455')
  trainerSprite(c, id, x, y, face, phase, c === ctx || silhouette ? t : 0, scale)
}
// 描边用：把同一帧的精灵画到别的画布上取轮廓。不画脚下的影子（影子半透明，会描出一圈椭圆），
// 待机动画用同一时刻，轮廓和屏幕上那一帧对得上。
let silhouette = false
function drawOn(g, fn) {
  const previous = c
  c = g
  silhouette = true
  try { fn(g) } finally { c = previous; silhouette = false }
}
export function previewTrainer(canvas, id, step = null, face = 0, scale = 2) {
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  trainerSprite(g, id, canvas.width/2, canvas.height-2*scale, face, step, 0, scale)
}

export function portrait(canvas, id, mon = false) {
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  c.clearRect(0, 0, 48, 48)
  if (mon) {
    const { width, height } = imgs[id + 'Idle'].bounds
    sprite(id, 24, 42, 0, 'Idle', Math.min(2, 40 / width, 38 / height), 0)
  } else {
    // Shoulder crop for dialogue. Reserve extra space above hats and the bun.
    const height = [25, 24, 23, 23, 23, 22, 22, 22, 22, 26, 24, 23, 25, 26][id]
    trainerSprite(c, id, 24, height * 2.5 + 2, 0, null, 0, 2.5)
  }
  c = ctx
}
function tower(x, y, k = 1, on = true) {
  c.save()
  c.translate(x, y)
  c.scale(k, k)
  for (let i = 0; i < 63; i++) {
    const w = 18 - floor(i / 8)
    rect(-w, -i, w * 2, 1, '#422f42')
    rect(-w + 1, -i, w * 2 - 2, 1, i > 22 && i < 38 ? '#df5143' : '#ffe7b6')
    rect(w - 8, -i, 7, 1, i > 22 && i < 38 ? '#a44145' : '#bea19a')
    rect(-w + 2, -i, 3, 1, '#fff2c15c')
  }
  for (let j = 0; j < 47; j++) {
    const v = floor(rnd(71 + j) * 57),
      u = floor((rnd(95 + j) - 0.5) * (24 - v * 0.16))
    rect(u, -v, 2, 1, '#65334422')
  }
  for (let [v, w] of [
    [0, 19],
    [21, 16],
    [38, 14],
    [58, 13],
  ]) {
    rect(-w, -v, w * 2, 2, '#62383e')
    rect(-w + 1, -v, w * 2 - 2, 1, '#c58a69')
    rect(-w + 1, -v - 1, w * 2 - 2, 1, '#ffeaaf')
  }
  rect(-21, 1, 42, 3, '#70534d')
  rect(-20, 1, 40, 1, '#dfbd82')
  for (let j of [17, 50]) {
    rect(-3, -j, 6, 9, '#9e5b4f')
    rect(-2, -j, 4, 8, '#323450')
    rect(-1, -j + 1, 2, 5, '#f2a56b')
  }
  rect(-5, -12, 10, 12, '#552f40')
  rect(-3, -10, 6, 10, '#925245')
  rect(-2, -5, 1, 1, '#ffdf88')
  rect(-17, -65, 34, 4, '#382c43')
  rect(-15, -61, 30, 2, '#995348')
  rect(-10, -80, 20, 15, '#382c43')
  rect(-8, -78, 16, 12, on ? '#ffe58c' : '#78afae')
  rect(-7, -77, 2, 10, '#fff1c588')
  rect(-3, -78, 1, 11, '#3f4149')
  rect(3, -78, 1, 11, '#3f4149')
  rect(-10, -80, 20, 1, '#ffc179')
  for (let i = -16; i <= 16; i += 4) rect(i, -70, 1, 6, '#493042')
  rect(-16, -70, 33, 1, '#493042')
  rect(-1, -98, 2, 13, '#382c43')
  rect(1, -96, 8, 4, '#ff7756')
  for (let i = 0; i < 11; i++) {
    rect(-14 + i, -80 - i, 28 - i * 2, 1, i === 0 ? '#382c43' : '#c9403f')
    rect(1, -80 - i, 11 - i, 1, '#952d42')
    rect(-12 + i, -80 - i, 2, 1, '#ff9561')
  }
  if (on) {
    glow(0, -73, 29, '#ffb02d')
    rect(-4, -76, 8, 7, '#fff8bd')
  }
  c.restore()
}
function bay(w, h, photo = false) {
  const s = h * (w < h * 0.8 ? 0.48 : 0.61),
    x = w * (photo ? 0.76 : w < 330 ? 0.77 : 0.745),
    k = Math.min(w / 310, h / 248) * 1.08
  const sky = c.createLinearGradient(0, 0, 0, h)
  for (let [p, col] of [
    [0, '#344f89'],
    [0.29, '#eb8986'],
    [s / h - 0.06, '#ffd287'],
    [s / h, '#fbd38f'],
    [s / h + 0.002, '#6798af'],
    [0.85, '#356484'],
    [1, '#153550'],
  ])
    sky.addColorStop(p, col)
  rect(0, 0, w, h, sky)
  const sun = w * 0.55
  glow(sun, s - 26, 78, '#ffe19e')
  oval(sun, s - 26, 18, 18, '#fff5bc')
  for (let i = 0; i < 45; i++) {
    const a = mod(w * rnd(i) + t * ((i % 3) + 1) * 0.4, w + 100) - 60,
      b = s * rnd(i + 56) * 0.87
    for (let j = 0; j < 6; j++)
      rect(a + j * 6, b - rnd(i + j) * 3, 12 + rnd(j) * 12, 1 + rnd(i) * 4, '#ffe6ae44')
  }
  for (let i = 0; i < w; i += 2) {
    const y =
      4 + Math.abs(i - sun) * 0.09 * (0.6 + sin(i * 0.046) * 0.34 + sin(i * 0.1) * 0.15 + rnd(i) * 0.09)
    rect(i, s - y, 2, y + 1, '#9e7690')
    rect(i, s - y * 0.42, 2, y * 0.42 + 1, '#665b7d')
  }
  for (let i = 0; i < w * 1.35; i++) {
    const a = mod(rnd(i + 10) * w + sin(i + t) * 1.7, w),
      b = rnd(i + 56) * (h - s)
    rect(a, s + b, rnd(i + 15) * 11 + 1, 1, Math.abs(a - sun) < 13 + b * 0.75 ? '#ffdc93aa' : '#9bd8e34d')
  }
  for (let i = 0; i < 8; i++) {
    const a = mod(t * 4 + w * 0.42 + i * 9, w),
      b = s * 0.49 + sin(i * 2) * 10 + i * 2
    line(a - 3, b, a, b + sin(t * 3 + i) * 1.7, '#4c435a')
    line(a, b + sin(t * 3 + i) * 1.7, a + 3, b, '#4c435a')
  }
  const ground = s + h * 0.095
  for (let i = 0; i < w; i += 2) {
    const y = ground + Math.min(38, Math.abs(i - x) ** 1.48 * 0.055) + rnd(i) * 3
    if (y - ground < 37 || i > x) {
      rect(i, y, 2, Math.max(1, ground + 43 - y), '#47405a')
      rect(i, y + 8, 2, rnd(i) * 18, '#5d475e')
      if (i % 6 === 0) rect(i, ground + 42, 6, 1, '#c7bbac')
      rect(i, y, 2, 5, '#907157')
      rect(i, y - 1, 2, 3, '#ecc771')
    }
  }
  const beam = c.createLinearGradient(x, 0, 0, 0)
  beam.addColorStop(0, '#fff3ab80')
  beam.addColorStop(1, '#fff3ab00')
  const oy = ground - 73 * k
  c.fillStyle = beam
  c.beginPath()
  c.moveTo(x, oy)
  c.lineTo(0, oy - 16 + sin(t * 0.6) * 20)
  c.lineTo(0, oy + 28 + sin(t * 0.6) * 20)
  c.fill()
  tower(x, ground, k)
  for (let i = 0; i < w; i += 2) {
    const y = h * 0.885 + sin(i * 0.04) * 2 + sin(i * 0.015) * 6 + rnd(i) * 4
    rect(i, y, 2, h - y, '#142d42')
    rect(i, y, 2, 4, '#294251')
    if (i % 6 === 0) {
      rect(i, y - 4 * rnd(i), 1, 10, '#142d42')
      rect(i, y - 4 * rnd(i), 2, 1, rnd(i + 1) > 0.5 ? '#ffc975' : '#e68062')
    }
  }
}
export function tickets(canvas, players, notes) {
  c=canvas.getContext('2d')
  c.save()
  c.scale(3,3)
  c.imageSmoothingEnabled=false
  rect(0,0,300,246,'#ffe9bf')
  rect(4,4,292,238,'#833f30')
  rect(5,5,290,236,'#fff1ce')
  const label=(str,x,y,font,w,col='#633a32')=>{
    c.fillStyle=col
    c.font='bold '+font+'px system-ui,sans-serif'
    c.textAlign='center'
    c.fillText(str,x,y,w)
  }
  for(let j=0; j<2; j++) {
    const x=150+j*48-24
    hero(dressed(players[j].look, players[j].outfit, players[j].accessories),x,45,0,null,1.35)
    sprite(players[j].partner, x+(j ? 30 : -30),47,0,'Idle',1.1,0)
  }
  // Two enamel pins shaped like maple leaves.
  for (const x of [43,257]) {
    c.save()
    c.translate(x,29)
    c.rotate(x<150 ? -0.15 : 0.15)
    oval(0,0,19,19,'#bc7436')
    oval(0,-1,18,18,'#f5c35d')
    oval(0,-1,15,15,'#244547')
    c.beginPath()
    for(const [u,v] of [[0,-13],[4,-6],[8,-8],[7,-2],[13,-3],[10,2],[12,3],[3,6],[1,5],[1,11],[-1,11],[-1,5],[-3,6],[-12,3],[-10,2],[-13,-3],[-7,-2],[-8,-8],[-4,-6]]) c.lineTo(u,v)
    c.closePath()
    c.fillStyle='#ed6840'
    c.fill()
    c.strokeStyle='#ffd875'
    c.lineWidth=1
    c.stroke()
    c.restore()
  }
  label('枫 桥 徽 章',150,64,14,190)
  for (let i=0;i<2;i++) {
    const y=73+82*i
    const color=i ? '#23605e' : '#a34232'
    rect(12,y,276,76,color)
    rect(13,y+1,274,74,i ? '#e3edcf' : '#ffdeab')
    rect(13,y+1,274,22,color)
    label('枫桥站　 →　 潮汐镇',115,y+16,12,188,'#fff6dc')
    label('18:10',251,y+16,13,65,'#fff6dc')
    for(let v=25;v<75;v+=5) rect(216,y+v,1,3,color)
    label(players[i].name+'　留给　'+players[1-i].name,114,y+41,11,193,color)
    label(notes[i],114,y+62,13,191)
    label('0'+(i+1),251,y+48,19,56,color)
    label('未检票',251,y+65,10,60,color)
  }
  c.restore()
  c=ctx
}

export function photo(canvas, players, votes, rescued) {
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  bay(320, 174, true)
  rect(0, 152, 320, 22, '#183844')
  const wide = votes[0] !== votes[1]
  const includeChair = rescued || votes.includes(1)
  c.save()
  c.translate(wide ? -8 : includeChair ? -22 : 14, 0)
  if (includeChair) {
    c.save()
    c.translate(282, 160)
    c.scale(1.7, 1.7)
    chair(0, 0)
    if (rescued) sprite('marill', 0, -7, 0, 'Idle', 0.85, 0)
    else {
      oval(0, -12, 3, 3, '#ee4d42')
      rect(0, -17, 3, 2, '#87be60')
    }
    c.restore()
  }
  hero(dressed(players[0].look, players[0].outfit, players[0].accessories), 108, 155, 0, null, 2)
  hero(dressed(players[1].look, players[1].outfit, players[1].accessories), 194, 155, 0, null, 2)
  sprite(players[0].owned[0], 70, 159, 0, 'Idle', 1.6, 0)
  sprite(players[1].owned[0], 232, 159, 0, 'Idle', 1.6, 0)
  sprite('lamp', 151, 157, 0, 'Idle', 1.5, 0)
  c.restore()
  c = ctx
}
function tile(u, v, x, y, n = 1, m = 1, k = 1) {
  c.drawImage(tiles, u * 16, v * 16, 16 * n, 16 * m, floor(x), floor(y), n * 16 * k, m * 16 * k)
}
const trim = '#44323a',
  wood = '#834a32',
  sunwood = '#da9255'
function timber(x, y, w, h) {
  rect(x, y, w, h, trim)
  rect(x + 1, y + 1, w - 2, h - 2, wood)
  rect(x + 1, y + 1, w - 2, 1, '#ffc978')
  rect(x + 1, y + 2, w - 2, 1, sunwood)
}
function house(x, y, red) {
  const roof = red
    ? ['#763839', '#a84135', '#c85637', '#e7804e', '#ffb566']
    : ['#1d4148', '#245760', '#307575', '#4f9891', '#93c7a1']
  c.save()
  c.translate(x, y)
  oval(5, 0, 57, 9, '#25332e42')
  rect(-47, -44, 94, 45, trim)
  rect(-45, -44, 89, 42, '#eec38c')
  for (let j = -33; j < -4; j += 5) {
    rect(-44, j, 88, 1, '#d79d71')
    rect(-43, j + 1, 82, 1, '#f6d498')
  }
  timber(-47, -5, 94, 5)
  for (const x of [-47, -16, 11, 42]) timber(x, -40, 5, 38)
  for (const xx of [-30, 29]) {
    timber(xx - 10, -29, 20, 20)
    rect(xx - 8, -26, 16, 13, '#36434a')
    rect(xx - 7, -25, 14, 10, '#51929b')
    for (let dx = -6; dx < 6; dx += 7) {
      rect(xx + dx, -24, 5, 5, '#9ac6b4')
      rect(xx + dx, -24, 2, 4, '#fff0c5')
    }
    rect(xx - 1, -26, 2, 14, wood)
    rect(xx - 7, -20, 14, 1, trim)
    timber(xx - 12, -13, 24, 5)
    tile(2, 26, xx - 8, -22)
  }
  rect(-10, -28, 20, 28, trim)
  for (let u = -8; u < 8; u += 4) {
    rect(u, -26, 4, 25, wood)
    rect(u, -25, 3, 22, '#ad6041')
    rect(u, -22, 1, 18, sunwood)
  }
  rect(-6, -24, 12, 9, trim)
  rect(-5, -23, 10, 6, '#f1a750')
  rect(-4, -22, 7, 4, '#ffe698')
  rect(-1, -24, 2, 8, wood)
  rect(4, -11, 3, 3, trim)
  rect(4, -11, 2, 2, '#ffe28a')
  for (let j = 0; j < 3; j++) {
    rect(-12 - j, j * 3 - 1, 24 + 2 * j, 4, '#786458')
    rect(-12 - j, j * 3 - 1, 24 + 2 * j, 2, '#dec69c')
  }
  rect(-44, -36, 88, 8, '#59303a55')
  timber(-53, -36, 106, 6)
  for (let i = -50; i <= 50; i += 10) rect(i - 2, -32, 4, 3, trim)
  for (let i = 0; i < 6; i++) {
    const w = 53 - i * 2,
      y = -39 - i * 5
    rect(-w - 1, y - 2, w * 2 + 2, 7, trim)
    for (let j = -w; j < w - 3; j += 6) {
      rect(j, y - 1, 6, 5, roof[0])
      rect(j, y - 1, 5, 4, roof[2])
      rect(j, y, 1, 3, roof[1])
      rect(j + 2, y, 2, 3, roof[3])
      rect(j + 3, y + 2, 1, 1, roof[4])
    }
  }
  timber(-45, -70, 90, 6)
  for (let j = 0; j < 18; j++) {
    rect(-19 + j, -33 - j, 38 - 2 * j, 1, roof[0])
    rect(-18 + j, -34 - j, 36 - 2 * j, 1, roof[2])
    for (let dx of [-19 + j, 18 - j]) rect(dx, -36 - j, 3, 4, roof[4])
  }
  oval(0, -40, 5, 5, trim)
  oval(0, -40, 4, 4, '#ffdf90')
  rect(-4, -41, 8, 2, wood)
  oval(0, -40, 2, 2, '#fffad9')
  if (!red) {
    rect(24, -81, 2, 18, trim)
    rect(26, -81, 13, 8, '#d44036')
    rect(26, -80, 10, 2, '#ff9560')
    rect(30, -79, 3, 4, '#ffe2a2')
  } else {
    timber(-30, -75, 10, 16)
    timber(-32, -76, 14, 5)
  }
  c.restore()
}
function chair(x, y) {
  for (let a of [-6, 5]) timber(x + a, y - 18, 3, 21)
  timber(x - 7, y - 17, 15, 6)
  timber(x - 8, y - 7, 17, 6)
  rect(x - 6, y - 8, 13, 3, '#ac5050')
  rect(x - 6, y - 8, 13, 1, '#f38360')
}
function tree(x, y, k = 1, maple = false) {
  c.save()
  c.translate(floor(x), floor(y))
  c.scale(k, k)
  oval(3, -2, 18, 6, '#253a334f')
  rect(-5, -24, 10, 24, trim)
  rect(-3, -18, 6, 17, wood)
  rect(-2, -12, 1, 10, sunwood)
  for (const [dx, dy, w] of [
    [0, -19, 16],
    [-8, -20, 10],
    [9, -21, 11],
    [-5, -28, 11],
    [7, -29, 10],
    [0, -34, 10],
  ]) {
    for (let i = -w; i <= w; i++) {
      const r = Math.sqrt(w * w - i * i) * 0.88
      rect(dx + i, dy - r, 1, 2 * r + 2, maple ? '#513039' : '#223636')
      rect(dx + i, dy - r, 1, r * 1.7 + 1, maple ? '#803c39' : '#275141')
      rect(dx + i, dy - r, 1, r * 1.35, maple ? '#bb5031' : '#367452')
      rect(dx + i, dy - r, 1, r * 0.74, maple ? '#e98339' : '#639346')
      if (i < w * 0.42) rect(dx + i, dy - r, 1, r * 0.35, maple ? '#ffcb5f' : '#98b64b')
    }
    for (let j = 0; j < 21; j++) {
      const u = dx + floor((rnd(j + dy + x) - 0.5) * w * 1.38),
        v = dy + floor((rnd(j + dx + y) - 0.64) * w)
      rect(u, v, 2, 2, j % 3 ? maple ? '#9e393688' : '#30624799' : maple ? '#ffda77cc' : '#bacb55bb')
    }
  }
  c.restore()
}
function streetLight(x, y) {
  oval(x + 3, y, 7, 2, '#28373069')
  rect(x - 2, y - 25, 4, 25, trim)
  rect(x - 1, y - 23, 1, 22, '#bd7745')
  timber(x - 3, y - 4, 6, 4)
  rect(x - 4, y - 31, 8, 10, trim)
  rect(x - 3, y - 30, 6, 7, '#ef9f4d')
  rect(x - 2, y - 29, 4, 5, '#fff5ba')
  timber(x - 6, y - 33, 12, 4)
  rect(x - 2, y - 35, 4, 2, trim)
}
const lights = [
  [140, 146],
  [257, 132],
  [536, 135],
  [468, 218],
  [318, 213],
  [70, 291],
  [312, 292],
  [666, 178],
  [553, 328],
]
// Maple Junction reuses the town's walkable paths and has a raised railway along the south edge.
function stationGround() {
  for (let y=477; y<820; y+=28)
    for (let x=-8; x<800; x+=24) tree(x+rnd(x+y)*10,y+rnd(y-x)*16,1.3+rnd(y+x)*0.6,true)
  for (let x = -10; x < 805; x += 22) {
    if (Math.abs(x - 392) > 36) tree(x, 49 + rnd(x) * 14, 1.2 + rnd(x+7)*0.5, true)
    tree(x, 465 + rnd(x)*24, 1.45, true)
  }
  for (const x of [14, 35, 738, 761])
    for (let y=75; y<325; y+=25) tree(x, y, 1.15, true)
  for (const x of [280, 316, 458, 493, 526]) tree(x, 113 + sin(x)*7, 1.26, true)
  tree(673, 232, 1.6, true)
  for (let i=0; i<760; i++) {
    const x=rnd(i)*750, y=rnd(i+943)*330
    rect(x, y, 2+rnd(i+13)*2, 1, ['#eea754','#cf673d','#fbd479'][i%3])
  }
  // Lemon ice stand.
  house(184,132,true)
  for (let i=0; i<11; i++) {
    const x = 140 + i*8
    rect(x,99,8,12,i%2 ? '#e37732' : '#fff3bd')
    rect(x+1,111,6,2,i%2 ? '#b2452e' : '#e8c384')
  }
  rect(150,114,68,14,'#56313a')
  timber(146,125,76,8)
  for (const x of [156,166,201,210]) {
    rect(x-2,119,5,6,'#83ccc1')
    oval(x,119,4,3,'#ffe281')
    rect(x+1,114,1,4,'#fffbe3')
  }
  // Ticket office, clock and brass station bell.
  house(608,130,false)
  for (const [r,col] of [[13,trim],[11,'#d89c4e'],[9,'#fff0bd']]) oval(608,79,r,r,col)
  line(608,79,608,85,trim,2)
  line(608,79,614,76,trim,1.5)
  for (const x of [566,645]) streetLight(x,134)
  // Paired semaphore controls at the old turntable.
  timber(224,255,83,32)
  for(let j=0; j<6; j++) {
    const x=228+j*13
    rect(x,260,10,19,'#453341')
    rect(x+4,263,2,14,'#f8ca80')
    rect(x+1,266+(j%2)*6,8,4,'#cd5942')
  }
  timber(219,248,93,8)
  for (const x of [85,111]) {
    timber(x,265,6,27)
    timber(x,277,6,12)
  }
  timber(81,268,42,6)
  timber(80,279,44,8)
  for (const x of [71,128,323,464,566,636]) streetLight(x,293)
  rect(0,321,768,94,'#59464a')
  for(let x=0;x<768;x+=28) {
    rect(x,321,27,13,'#b89371')
    rect(x,322,27,2,'#ffdb8f')
    rect(x,330,27,2,'#f8ba55')
    rect(x,335,27,5,'#896652')
  }
  for(let x=0; x<768; x+=11) timber(x,351,7,41)
  for(const y of [357,380]) {
    rect(0,y,768,6,'#312933')
    rect(0,y,768,3,'#a2a4a0')
    rect(0,y,768,1,'#edd6a5')
  }
  for(let x=-24; x<808; x+=25) tree(x,437+rnd(x)*22,1.14+rnd(x+63)*0.45,true)
}

function carriage(x, y) {
  for (const dx of [17,33,103,119]) {
    oval(x+dx,y,7,7,'#302b36')
    oval(x+dx,y,3,3,'#b0906d')
  }
  rect(x-3,y-6,144,5,trim)
  rect(x,y-48,136,44,trim)
  rect(x+2,y-46,132,39,'#bc4d3b')
  rect(x+2,y-42,132,23,'#ffe1ab')
  rect(x+2,y-16,132,2,'#ffd581')
  rect(x-2,y-50,140,6,'#353040')
  rect(x+2,y-53,132,6,'#607074')
  rect(x+5,y-53,126,2,'#a5aaa1')
  for (const dx of [8,27,46,65,84,111]) {
    rect(x+dx,y-38,15,16,trim)
    rect(x+dx+1,y-37,13,14,'#faad4c')
    rect(x+dx+1,y-36,13,8,'#ffec9a')
    rect(x+dx+7,y-37,1,14,wood)
  }
  rect(x+105,y-18,25,10,'#7d3c3c')
  for(const dx of [104,130]) rect(x+dx,y-42,1,34,trim)
}

export function farewell(canvas, players, pet, keeper, outcome) {
  c = canvas.getContext('2d')
  c.save()
  c.scale(3,3)
  c.imageSmoothingEnabled=false
  rect(0,0,300,200,'#ffeac2')
  rect(5,5,290,190,'#744135')
  rect(6,6,288,188,'#fff2ce')
  c.save()
  c.beginPath()
  c.rect(12,12,276,120)
  c.clip()
  c.drawImage(mapleTerrain,395,240,276,120,12,12,276,120)
  carriage(54,149)
  for (let i=0;i<2;i++) {
    hero(dressed(players[i].look, players[i].outfit, players[i].accessories),104+92*i,90,0,null,1.75)
    sprite(players[i].owned[0],69+162*i,92,0,'Idle',1.15,0)
  }
  if (keeper == null) hero(10,150,77,0,null,1.5)
  sprite(pet,150,98,0,'Idle',1.65,0)
  c.restore()
  c.textAlign='center'
  c.fillStyle='#984a2c'
  c.font='bold 11px system-ui,sans-serif'
  c.fillText('枫桥站　·　'+players.map(p=>p.name).join(' 和 '),150,154,262)
  c.fillStyle='#3a3c37'
  c.font='bold 14px system-ui,sans-serif'
  c.fillText(outcome,150,178,263)
  c.restore()
  c=ctx
}

function egg(x,y,spots) {
  oval(x,y,6,2,'#492b3066')
  oval(x,y-6,5.5,7,trim)
  oval(x,y-6,4.5,6,'#fff6d2')
  oval(x+2,y-8,1.6,2,spots)
  oval(x-2,y-4,1.8,1.3,spots)
}

function forestStop(s) {
  const camp = s.camp
  const x = camp ? 425 : 271
  hero(11,x,119,0,null,.9)
  egg(x+6,121,'#709d74')
  sprite(16,camp ? 502 : 337,123,0,'Idle',.8)
  for (let i=0;i<32;i++) {
    const u = 458-i
    rect(u,77+i,2*i+1,3,'#295151')
    rect(u+2,78+i,Math.max(1,2*i-2),2,i%6===0?'#83bc98':'#579f86')
    rect(458,78+i,Math.max(1,i-2),2,'#f1d690')
  }
  rect(450,94,16,17,'#33534c')
  if(!camp) return
  hero(12,483,108)
  oval(458,120,11,3,'#805237')
  oval(458,118,10,2,'#e0aa53')
  if(!s.hatched) egg(458+(s.hatching ? sin(t*27)*2 : 0),118,'#e39d57')
  else {
    glow(458,110,20,'#fff896aa')
    sprite(9,458,118,0,'Idle',.7)
    for(let i=0;i<9;i++) rect(442+rnd(i)*32,93+mod(rnd(i+41)*30-t*11,28),1.5,1.5,'#fff69d')
  }
}

let runningAt = null
function stationStory(s) {
  if (s.orchard) {
    house(184,132,false)
    for (const x of [109,260,310,478,536]) {
      tree(x,131,1.25,true)
      for(let i=0;i<5;i++) oval(x-10+i*5,105+rnd(x+i)*9,2.3,2.8,'#ed6b31')
    }
    rect(219,117,14,10,trim)
    rect(220,118,12,8,'#fff4bb')
    rect(223,119,6,1,trim)
    line(229,119,225,125,trim)
    if (s.visiting) hero(13,184,134)
    else {
      sprite(15,370,154,0,'Idle',.8)
      sprite(5,411,154,0,'Idle',.8)
    }
    return
  }
  if(s.postRun) {
    hero(12,368,215)
    hero(11,412,215)
    sprite(6,350,224,0,'Idle',.78)
    sprite(7,430,224,0,'Idle',.78)
  }
  // Letter box tucked under the bench.
  rect(91,285,22,10,'#69393a')
  rect(92,286,20,7,'#ae4434')
  rect(95,287,14,2,trim)
  if (s.following) {
    const b = actors[s.keeper ?? 0]
    const home = s.decisions.length && s.keeper == null
    if (!home) sprite(s.pet,Math.round(b.x+14), Math.round(b.y+22),b.moving ? b.face : 0,
      b.moving ? 'Walk' : 'Idle',.78)
    else {
      house(479,67,true)
      for (const x of [419,438,457,476,495,514,533]) timber(x,104,17,5)
      sprite(s.pet,433,89,2,'Idle',.9)
    }
    hero(10,453,90,2)
    return
  }
  if (!s.waiting) {
    hero(10,571,150,6)
    return
  }
  hero(10,471,292,6)
  if (s.train) {
    if (runningAt==null) runningAt=t
    const age=t-runningAt
    const travel=Math.min(1,age/3.2)
    const x=458+140*travel
    sprite(s.pet,x,321,travel<1?6:0,travel<1?'Walk':'Idle',.92)
  } else {
    runningAt=null
    sprite(s.pet,s.resting ? 489 : 529,319, s.resting ? 2 : 0,'Idle',.86)
  }
}

let departingAt = null
function station(s) {
  rect(0,0,768,600,'#835346')
  c.drawImage(mapleTerrain,0,0)
  if (!s.gone) departingAt=null
  else if (departingAt===null) departingAt=t
  if (s.train || s.gone) {
    const dx=s.gone ? Math.min(800, (t-departingAt)**2*100) : 0
    for (let j=0;j<4;j++) carriage(212+j*140+dx,372)
  }
  const light=s.green?'#80ffbb':'#ff8255'
  for (const x of [231,301]) {
    timber(x,230,5,23)
    rect(x-4,221,13,16,trim)
    oval(x+2,229,4,4,light)
    glow(x+2,229,12,light+'77')
  }
  if (s.forest) forestStop(s)
  else if (s.stationStory) stationStory(s)
  else if (s.atRing) {
    hero(10,390,211)
    sprite(14,362,216,0,'Idle',0.85)
    sprite(16,419,216,0,'Idle',0.85)
  } else if (s.atSwitch) {
    hero(10,307,300,2)
    if (s.green) {
      sprite(14,323,300,2,'Idle',0.74)
      sprite(16,337,300,2,'Idle',0.74)
    }
  }
  else hero(10,568,151,6)
  for (let j=0; j<54; j++) {
    const x=mod(rnd(j+34)*821+t*11,815)-22
    const y=mod(rnd(j+81)*438+t*17,433)
    rect(x+sin(t+j)*4, y, 2+sin(t*3+j), 1.6, j%2?'#ffc95e':'#dd6438')
  }
}

function town(maple = false) {
  const terrain = document.createElement('canvas')
  terrain.width = 768
  terrain.height = maple ? 810 : 460
  c = terrain.getContext('2d')
  c.imageSmoothingEnabled = false
  const sand = ['#ae835a', '#c59866', '#d1aa74', '#d8b37d', '#e2be86']
  const lawn = maple ? ['#846640','#958142','#b49648','#c2a855','#dbb45c'] : ['#558053', '#73924f', '#839f50', '#90a954', '#a2b14e']
  const track = (x, y) =>
    Math.min(
      Math.max(Math.abs(y - 155), 80 - x, x - 676),
      Math.max(Math.abs(y - 173), 207 - x, x - 611),
      Math.max(Math.abs(x - 184), 120 - y, y - 309),
      Math.abs(x - 391 + sin(y * 0.062) * 3),
      Math.max(Math.abs(x - 608), 130 - y, y - 297),
      Math.max(Math.abs(y - 305), 97 - x, x - 608),
      Math.max(Math.abs(x - 528), 300 - y),
      Math.max(Math.abs(y - 246), 181 - x, x - 666),
      Math.hypot(x - 390, (y - 247) * 1.28) - 57,
    )
  const ground = c.createImageData(768, 460)
  const rgb = (hex) => hex.match(/[a-f0-9]{2}/gi).map((v) => parseInt(v, 16))
  const grasses = lawn.map(rgb),
    path = sand.map(rgb),
    water = ['#d4f1c4', '#6dc6ae', '#3cae9f', '#268f96', '#247789', '#24677c'].map(rgb)
  for (let x = 0; x < 768; x++) {
    const shore = 339 + sin(x * 0.056) * 2 + sin(x * 0.078) * 2 + rnd(floor(x / 3)) * 2
    for (let y = 0; y < 460; y++) {
      const n = rnd(floor(x / 3) + floor(y / 2) * 773),
        grain = rnd(x + y * 773)
      const patch =
        sin(x * 0.16 + y * 0.035) * 0.52 +
        sin(y * 0.37 + x * 0.089) * 0.24 +
        sin(x * 0.067 - y * 0.104) * 0.45
      const dist = track(x, y) + patch * 2 + n * 3 + grain * 1.4
      const depth = y - shore
      let col
      if (depth > 1)
        col =
          water[
            depth < 3
              ? 0
              : depth < 7
                ? 1
                : depth < 16 + 5 * patch
                  ? 2
                  : depth < 37 + 7 * patch
                    ? 3
                    : depth < 76
                      ? 4
                      : 5
          ]
      else if (depth > -10 + patch * 2 + n * 2 || dist < 15)
        col =
          path[
            depth > -4
              ? 4
              : dist > 13 && depth < -8
                ? 1
                : grain < 0.03
                  ? 1
                  : n + patch * 0.23 > 0.65
                    ? 3
                    : 2
          ]
      else
        col =
          grasses[
            dist < 17 ? 0 : Math.max(1, Math.min(4, Math.round(2.35 + patch * 0.9 + (n - 0.5) * 0.72)))
          ]
      const idx = 4 * (y * 768 + x)
      ground.data[idx] = col[0]
      ground.data[idx + 1] = col[1]
      ground.data[idx + 2] = col[2]
      ground.data[idx + 3] = 255
    }
  }
  c.putImageData(ground, 0, 0)
  for (let i = 0; i < 3100; i++) {
    const x = floor(rnd(i + 86) * 766),
      y = floor(rnd(i * 7 + 13) * 330)
    const d = track(x, y)
    if (d < 14) {
      if (i % 4 === 0) {
        const w = 2 + floor(rnd(i + 3) * 5)
        rect(x, y, w, 2, '#ac805b99')
        rect(x, y, w - 1, 1, '#ebc389')
      }
    } else if (i % 18 === 0) {
      tile(1, 27, x - 7, y - 12)
    } else {
      rect(x - 1, y, 4, 1, '#587740')
      rect(x, y - 1, 1, 1, '#557543')
      rect(x + 2, y - 2, 1, 2, '#5c7e42')
      rect(x - 1, y - 2, 1, 1, '#c6cf63')
      rect(x + 2, y - 3, 1, 1, '#bbcd60')
      if (i % 17 === 0) {
        rect(x, y - 4, 3, 2, i % 2 ? '#fff0a8' : '#ef915b')
        rect(x + 1, y - 5, 1, 2, '#ffca51')
      }
    }
  }
  // Inlaid stone rim, cream boundary stripe and worn centre mark echo the battle arena.
  for (let i = 0; i < 52; i++) {
    const a = (i / 52) * 2 * Math.PI,
      x = 390 + Math.cos(a) * 69,
      y = 247 + sin(a) * 53
    if (Math.abs(sin(a)) < 0.28 || Math.abs(Math.cos(a)) < 0.24) continue
    rect(x - 5, y - 3, 11, 8, '#6a5546')
    rect(x - 5, y - 4, 10, 6, i % 3 ? '#b29d78' : '#a18e6d')
    rect(x - 4, y - 4, 8, 1, '#e4cc95')
    rect(x - 2, y, 3, 1, '#8e7457')
  }
  c.strokeStyle = '#f9df9e'
  c.lineWidth = 2
  for (const r of [48, 13, 8]) {
    c.beginPath()
    c.ellipse(390, 247, r, r * 0.77, 0, 0, 7)
    c.stroke()
  }
  for (const x of [342, 403]) rect(x, 246, 35, 2, '#fbe2ad')
  for (let i = 0; i < 500; i++) {
    const x = 326 + rnd(i + 183) * 128,
      y = 198 + rnd(i + 321) * 98
    if (Math.hypot(x - 390, (y - 247) * 1.28) < 60) rect(x, y, 2, 1, i % 2 ? '#a174506b' : '#efd29191')
  }
  if (maple) {
    stationGround()
    c = ctx
    return terrain
  }
  // Evergreens beyond the footpath, with smaller trees at the forest edge.
  for (let y = -8; y < 80; y += 20) {
    for (let x = -8; x < 790; x += 23) {
      if (x > 359 && x < 429) continue
      const k = rnd(x + y)
      tree(x, y - 20 + k * 9, 1.02 + k * 0.48)
    }
  }
  for (let x of [0, 29, 738, 766]) for (let y = 70; y < 318; y += 26) tree(x, y + rnd(x + y) * 14, 1.24)
  for (let x of [55, 233, 420, 617])
    for (let i = 0; i < 6; i++) {
      const u = x + i * 15
      if (u > 354 && u < 431) continue
      timber(u, 96, 18, 5)
      timber(u, 103, 18, 5)
      timber(u - 2, 92, 5, 19)
    }
  for (const [x, y] of [
    [90, 118],
    [273, 102],
    [474, 113],
    [509, 98],
    [685, 114],
    [82, 214],
    [118, 221],
    [488, 210],
    [525, 207],
    [690, 316],
    [635, 320],
  ]) {
    tile(8, 7, x - 15, y - 30, 1, 1, 2)
    if (y < 120) tree(x + 8, y, 1.03)
  }
  house(184, 132, false)
  house(266, 287, true)
  tower(608, 130, 1, false)
  tree(673, 233, 1.57)
  for (const [x, y] of [
    [654, 211],
    [671, 201],
    [692, 209],
  ]) {
    rect(x, y, 1, 16, trim)
    rect(x - 2, y + 10, 5, 5, '#ffe59c')
    rect(x - 1, y + 15, 2, 8, '#d95342')
  }
  for (const x of [84, 116]) {
    timber(x, 251, 5, 42)
    timber(x - 3, 288, 11, 6)
  }
  timber(80, 246, 45, 8)
  for (let i = 0; i < 5; i++) rect(77 + i * 3, 245 - i * 2, 51 - i * 6, 3, i % 2 ? '#214551' : '#488279')
  rect(100, 254, 4, 26, trim)
  for (let j = 0; j < 14; j++) {
    const w = 7 + floor(j / 5)
    rect(102 - w, 255 + j, 2 * w, 1, '#764333')
    rect(103 - w, 255 + j, 2 * w - 4, 1, '#d78832')
    rect(104 - w, 255 + j, 3, 1, '#ffcf5f')
  }
  timber(90, 268, 24, 5)
  rect(92, 269, 20, 2, '#ffd466')
  rect(99, 273, 6, 4, wood)
  for (const [x, y] of lights) streetLight(x, y)
  for (let x of [74, 124, 198, 310, 449, 576, 644]) tile(0, 26, x, 324)
  for (let x = 505; x < 553; x += 16) for (let y = 329; y < 408; y += 16) tile(21, 26, x, y)
  for (let i = 0; i < 10; i++) {
    const y = 329 + i * 8
    timber(504, y, 49, 9)
    rect(507 + rnd(i) * 13, y + 5, rnd(30 + i) * 17 + 6, 1, '#b2663b')
    rect(511, y + 3, 1, 1, trim)
    rect(546, y + 3, 1, 1, trim)
  }
  for (const x of [501, 549])
    for (let i = 0; i < 4; i++) {
      const y = 327 + i * 24
      timber(x, y, 8, 15)
      rect(x, y + 6, 8, 3, '#c9b27a')
      oval(x + 4, y, 4, 2, '#ffd696')
      oval(x + 4, y, 2, 1, '#b77947')
    }
  // The landing is wide enough for both trainers, their companions and the lifebuoy.
  for (let j = 0; j < 7; j++) {
    const y = 366 + j * 7
    timber(479, y, 101, 8)
    for (let x = 482; x < 576; x += 20) {
      rect(x, y + 4, 2, 1, trim)
      rect(x + 4, y + 5, rnd(x + j) * 12 + 2, 1, '#ad623c')
    }
  }
  for (let x of [478, 574])
    for (let y of [360, 404]) {
      timber(x, y, 8, 13)
      oval(x + 4, y, 4, 2, '#eac27a')
      rect(x, y + 6, 8, 2, '#ccb17e')
    }

  c = ctx
  return terrain
}
function skiff() {
  const y = 359 + Math.round(sin(t * 2) * 1.2)
  line(482, 365, 454, y + 3, '#44323a', 2)
  line(482, 364, 454, y + 2, '#ffda8b')
  c.save()
  c.translate(454, y)
  oval(0, 28, 16, 25, '#122d495e')
  for (let j = 0; j <= 47; j++) {
    const width = Math.min(14, 2 + Math.floor(j * 0.8), 10 + Math.floor((47 - j) * 0.4))
    rect(-width, j, width * 2, 1, '#33283a')
    if (j > 0 && j < 46) rect(1 - width, j, width * 2 - 2, 1, '#e58143')
    if (j > 1 && j < 44) rect(2 - width, j, width * 2 - 4, 1, '#ffe2a0')
    if (j > 4 && j < 42) rect(4 - width, j, width * 2 - 8, 1, j % 5 ? '#86513c' : '#663833')
  }
  for (let dy of [12, 25, 37]) timber(-11, dy, 22, 4)
  line(-8, 10, 10, 34, '#503039', 3)
  line(-8, 10, 10, 34, '#f2b565', 1.5)
  for (let i = 0; i < 7; i++) rect(6 + floor(i * 0.8), 31 + i, 5, 1, '#d78841')
  for (let j of [0, 1]) rect(-17 + j * 30, 28 + floor(sin(t + j) * 5), 4, 1, '#90e7cd')
  c.restore()
}
const followerScale = 0.56
let lastTime = 0
function harbour(s) {
  rect(cam[0], cam[1], W, H, '#24677c')
  c.drawImage(terrain, 0, 0)
  for (let i = 0; i < 530; i++) {
    const x = mod(rnd(i) * 940 + t * 2, 940) - 90
    const y = 344 + rnd(i + 12) * 294
    if (
      (x > 493 && x < 562 && y < 412) ||
      (x > 470 && x < 587 && y > 360 && y < 421) ||
      (x > 434 && x < 470 && y < 407)
    )
      continue
    rect(x, y, 2 + rnd(i + 14) * 8, 1, sin(i + t * 2) > 0.43 ? '#b4f5dcaa' : '#6abec877')
  }
  if (cam[1] + H > 354 && cam[0] < 485 && cam[0] + W > 434) skiff()
  if (s.lit) {
    tower(608, 130, 1, true)
    glow(608, 57, 50, '#ffc85777')
    line(608, 57, 530 + sin(t) * 140, 397, '#ffed9e44', 13)
  }
  chair(650, 141)
  if (s.berry) {
    oval(650, 130, 4, 4, '#802c3f')
    oval(650, 129, 3.5, 3.5, '#e24842')
    rect(648, 127, 2, 1, '#ffbd7f')
    rect(650, 123, 4, 3, '#3d784d')
  }
  if (s.atPier) {
    sprite('lamp', 508, 372, 6)
    c.beginPath()
    c.ellipse(508, 364, 10, 3, 0, 0, Math.PI)
    c.strokeStyle = '#ff6e48'
    c.lineWidth = 4
    c.stroke()
    for (const x of [501, 512]) rect(x, 365, 3, 4, '#ffebbd')
  } else if (s.departure) sprite('lamp', 424, 92, 3)
  else if (s.sheltered) {
    hero(9, 570, 140, 6)
    sprite('marill', 650, 134, 0, 'Idle', 0.85)
    sprite('lamp', 674, 135, 2)
    // The second berry from the first photograph.
    if (s.shared) {
      for (const x of [653, 667]) {
        oval(x, 130, 2.5, 2, '#dc3b3b')
        rect(x - 2, 128, 4, 2, '#ffdda4')
      }
    } else {
      oval(651, 130, 3, 3, '#eb4042')
      rect(650, 128, 2, 1, '#ffbf8a')
      rect(651, 125, 3, 2, '#3d784d')
    }
  } else sprite('lamp', 570, 134, 6)
  hero(8, 243, 146)
  if (s.marill && !s.sheltered) sprite('marill', s.atPier ? 542 : 602, (s.atPier ? 369 : 380) + sin(t * 4) * 2)
  if (s.granny) hero(9, 146, 289)
  else if (s.atPier && !s.storm) hero(9, 529, 363)
}
function world(s, me) {
  const a = s.scene,
    walk = ['walk', 'split', 'search'].includes(a.kind)
  const dt = Math.min(0.1, t - lastTime),
    ease = (rate) => 1 - Math.exp(-dt * rate)
  lastTime = t
  s.players.forEach(({ pos: [x, y] }, i) => {
    const b = (actors[i] ??= {
      x,
      y,
      px: x + (i ? 21 : -21),
      py: y + 10,
      gait: i * 3,
      face: 0,
      lastStep: 0,
      petGait: 0,
    })
    const d = Math.hypot(x - b.x, y - b.y)
    // The network sends 75 ms snapshots. Advance the gait by actual travel so
    // slow steering, variable frame rates and stopping at walls do not cause sliding.
    const teleport = d > 100
    const amount = teleport ? 1 : Math.min(ease(14), (dt * 68) / Math.max(d, 0.01))
    if (!teleport && d > 0.55) {
      const distance = amount * d
      b.gait += distance / 6
      if (distance > 0.04) {
        b.face = Math.round((Math.atan2(b.x - x, y - b.y) * 4) / Math.PI + 8) % 8
        b.lastStep = t
      }
    }
    b.x += (x - b.x) * amount
    b.y += (y - b.y) * amount
    b.moving = t - b.lastStep < 0.09 && b.lastStep > 0
    if (teleport) {
      b.px = x + (i ? 21 : -21)
      b.py = y + 10
    }
    const fromX = b.px,
      fromY = b.py
    const dx = b.x - b.px,
      dy = b.y - b.py,
      dist = Math.hypot(dx, dy)
    if (!b.moving) {
      b.px += (b.x + (i ? 21 : -21) - b.px) * ease(5)
      b.py += (b.y + 11 - b.py) * ease(5)
    } else if (dist > 18) {
      b.px += dx * (1 - 17 / dist) * ease(13)
      b.py += dy * (1 - 17 / dist) * ease(13)
    }
    const petStep = Math.hypot(b.px - fromX, b.py - fromY)
    b.petMoving = petStep > dt * 9
    if (b.petMoving) {
      b.petGait += petStep / 108
      b.petFace = Math.round((Math.atan2(fromX - b.px, b.py - fromY) * 4) / Math.PI + 8) % 8
    }
  })
  const b = actors[me]
  const cx = !walk && Math.abs(actors[0].x - actors[1].x) < 135 ? (actors[0].x + actors[1].x) / 2 : b.x
  cam = [
    Math.max(0, Math.min(768 - W, Math.round(cx - W / 2))),
    Math.max(0, Math.round(b.y - H * (s.train || s.gone ? 0.24 : walk ? 0.5 : 0.4))),
  ]
  c.save()
  c.translate(-cam[0], -cam[1])
  if (s.maple) station(s)
  else harbour(s)
  if (walk) {
    const [x, y, name] = meta.places[a.target]
    marker(x, y, 18, '#ffda64')
    if (a.dest) marker(...a.dest, 6, '#f7ffea')
    if (x - cam[0] > 34 && x - cam[0] < W - 34 && y - cam[1] > 97 && y - cam[1] < H - 32) {
      const v = y - 62 + sin(t * 3)
      rect(x - 30, v, 60, 14, '#142d30e8')
      rect(x - 30, v + 13, 60, 1, '#ecc065')
      text(name, x, v + 10, 8, '#ffe399')
    }
  }
  // Crossing only affects drawing order and redundant labels. Never push an actor away.
  const self = actors[me],
    other = actors[1 - me]
  const close = Math.abs(self.x - other.x) < 16 && Math.abs(self.y - other.y) < 22
  const labelOverlap =
    Math.abs(self.y - other.y) < 12 &&
    Math.abs(self.x - other.x) < Math.min(56, 5 + 4 * (s.players[0].name.length + s.players[1].name.length))
  const drawables = []
  s.players.forEach((p, i) => {
    const { x, y, px, py, moving, gait, face, petMoving, petGait, petFace } = actors[i]
    const petOverlaps = actors.some((h) => Math.abs(h.x - px) < 17 && Math.abs(h.y - py) < 20)
    drawables.push([
      petOverlaps ? -1 : py,
      () =>
        sprite(
          p.partner,
          px,
          py,
          petMoving ? petFace : 0,
          petMoving ? 'Walk' : 'Idle',
          followerScale,
          petMoving ? petGait : t,
        ),
    ])
    drawables.push([
      close && i === me ? Infinity : y,
      () => hero(dressed(p.look, p.outfit, p.accessories), x, y, moving ? face : walk ? p.face : 0, moving ? gait : null),
    ])
    if (walk && (i === me || !(labelOverlap || close))) {
      const nameX = Math.max(cam[0] + 26, Math.min(x, cam[0] + W - 26))
      if (!actors.some((h) => h !== actors[i] && Math.abs(h.x - x) < 14 && h.y < y - 9 && h.y > y - 35))
        text(p.name + (s.ready[i] ? ' ✓' : ''), nameX, y - 27, 7.5, me === i ? '#fff3ac' : 'white')
    }
  })
  for (const [, draw] of drawables.sort((a, b) => a[0] - b[0])) draw()
  c.restore()
  weather(s)
  if (!s.maple && (s.storm || s.dusk))
    for (const [x, y] of lights) {
      const u = x - cam[0],
        v = y - cam[1] - 26
      if (u > -30 && u < W + 30 && v > -30 && v < H + 30) glow(u, v, 22, '#ffba5090')
    }
  const shade = c.createRadialGradient(
    W * 0.5,
    H * 0.45,
    H * 0.16,
    W * 0.5,
    H * 0.45,
    Math.max(W, H) * 0.64,
  )
  shade.addColorStop(0, '#09293000')
  shade.addColorStop(1, '#11273755')
  rect(0, 0, W, H, shade)
  if (!s.storm && !s.dusk) {
    glow(0, 0, W * 0.64, '#ffda6930')
    for (let i = 0; i < 18; i++)
      rect(mod(rnd(i) * W + t * 5, W), mod(rnd(i + 23) * H + t * 4, H), 2, 1, '#fff2a793')
  }
}
function marker(x, y, r, col) {
  c.strokeStyle = col
  c.lineWidth = 1.5
  c.beginPath()
  c.ellipse(x, y, r + sin(t * 4) * 1.5, r * 0.38, 0, 0, 7)
  c.stroke()
}
function weather(s) {
  if (s.storm) {
    rect(0, 0, W, H, '#2638684f')
    for (let j = 0; j < 18; j++) {
      let x = mod(rnd(j + 59) * W, W),
        y = mod(rnd(j + 204) * H, H),
        life = mod(t * 1.25 + rnd(j), 1)
      if (life < 0.43 && y + cam[1] > 340) {
        c.beginPath()
        c.strokeStyle = '#b9deef66'
        c.lineWidth = 0.7
        c.ellipse(x, y, life * 12, life * 4, 0, 0, 7)
        c.stroke()
      }
    }
    for (let i = 0; i < 100; i++) {
      let x = mod(rnd(i) * W - t * 60, W),
        y = mod(rnd(i + 4) * H + t * 150, H)
      line(x, y, x - 3, y + 6, '#dfedff77', 0.6)
    }
  } else if (s.dusk) {
    if (s.maple) {
      rect(0,0,W,H,'#85264745')
      for (const x of [323,464,566,636]) glow(x-cam[0],267-cam[1],30,'#ffbe6d9a')
      return
    }
    rect(0, 0, W, H, '#50245445')
    glow(608 - cam[0], 50 - cam[1], 105, '#ffdc7c9e')
    for (let i = 0; i < 50; i++)
      rect(rnd(i) * W + sin(i + t) * 6, rnd(i + 3) * H + sin(3 * i + t) * 5, 1, 1, '#fff69c')
  }
}
export function position(x, y, goal, maple) {
  const u = floor(x / zoom) + cam[0],
    v = floor(y / zoom) + cam[1]
  const [gx, gy] = meta.places[goal]
  if (Math.abs(u - gx) < 32 && v >= gy - 66 && v < gy + 14) return 'goal'
  const idx = meta.blocks.findIndex(([l, t, r, b]) => u >= l && u <= r && v >= t && v <= b)
  if (idx >= 0) {
    const key = (maple ? ['ice','depot','switch','tree','bench'] : ['lab', 'light', 'shed', 'tree', 'bell'])[idx]
    return key === goal ? 'goal' : meta.places[key].slice(0, 2)
  }
  if (maple && v > 324) return null
  if (u < 55 || u > 714 || v < 64 || (v > 324 && !(u >= 507 && u <= 550 && v <= 403))) return null
  return [u, v]
}
async function loadSheet(key) {
  const im = new Image()
  im.src = './' + key + '.png'
  await im.decode()
  if (meta.sprites[key]) im.bounds = measure(im, ...meta.sprites[key])
  imgs[key] = im
}
const pendingSheets = new Map()
export function loadWild(keys) {
  const sheets = []
  for (const id of keys) {
    for (const anim of ['Walk','Idle']) {
      const key='wild_'+id+anim
      if (!meta.sprites[key] || imgs[key]) continue
      if (!pendingSheets.has(key)) {
        pendingSheets.set(key,loadSheet(key).finally(()=>pendingSheets.delete(key)))
      }
      sheets.push(pendingSheets.get(key))
    }
  }
  return Promise.all(sheets)
}
function bake(width, height, fn) {
  const canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  const previous = c
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  try { fn(c) } finally { c = previous }
  return canvas
}
export async function init(data) {
  meta = data
  field.init(data, {sprite, hero, dressed, previewTrainer, tree, house, tower, streetLight, rect, oval, line, glow, bake, drawOn, rnd, imgs, photo})
  await Promise.all([loadTrainers(), loadSheet('tiles'),
    ...['world-houses','world-landscape'].map(key=>loadSheet(key).catch(()=>console.warn('Using fallback scenery',key))),
    ...Object.keys(meta.sprites).filter(k => !k.startsWith('wild_')).map(loadSheet)])
  tiles = imgs.tiles
  terrain = town()
  mapleTerrain = town(true)
}
export function draw(s, me) {
  t = performance.now() / 1000
  const w = board.clientWidth,
    h = board.clientHeight
  zoom = s?.scene.kind === 'field' && s.players[me].region>=meta.field.zones.length ? Math.min(w/278,h/314,3) :
    s?.scene.kind === 'field' ? Math.max(w/780, h/540, Math.min(w/252,h/215,2.85)) : Math.max(1.25, w / 760, h / 610, Math.min(w / 210, h / 204, 3.25))
  if (
    w * 2 !== labels.width ||
    h * 2 !== labels.height ||
    W !== Math.ceil(w / zoom) ||
    H !== Math.ceil(h / zoom)
  ) {
    labels.width = w * 2
    labels.height = h * 2
    ink.scale(2, 2)
    W = Math.ceil(w / zoom)
    H = Math.ceil(h / zoom)
    board.width = W * RESOLUTION
    board.height = H * RESOLUTION
    ctx.scale(RESOLUTION, RESOLUTION)
    ctx.imageSmoothingEnabled = false
  }
  c = ctx
  ink.clearRect(0, 0, w, h)
  if (!s || ['lobby', 'photo', 'postcard', 'wildResult'].includes(s.scene.kind)) {
    actors = []
    bay(W, H)
  } else if (s.scene.kind === 'field') field.draw(ctx, s, me, W, H, t)
  else if (s.fight) rect(0, 0, W, H, '#132b33')
  else {
    world(s, me)
  }
}

// Modern Interiors Free v2.2 by LimeZu. Non-commercial use only. Generated by pack_trainers.cjs.
const trainerAtlas =
  'data:,'
