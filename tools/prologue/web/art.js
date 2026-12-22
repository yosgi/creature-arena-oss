// 野外画面只要 world.js（不带 field.js 的界面），只画画面的页面也能直接用。
import * as world from './world.js'
import { drawGear } from './gear_art.js'
import { PEOPLE, lookOf, paintTrainer } from './trainer_art.js'
const RESOLUTION = 2
// Native pixel coordinates. Faces use the project's eight-row animation layout.
const board = document.querySelector('#world'),
  ctx = board.getContext('2d')
let c = ctx,
  W,
  H,
  t,
  tiles,
  meta,
  zoom = 1,
  imgs = {}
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
    k = floor(phase * (anim === 'Sleep' ? 1.2 : anim === 'Idle' ? 6 : 10)) % n
  const row=Math.min(mod(8-face,8),Math.floor(im.height/h)-1)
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
// 人物是自己画的（trainer_art.js）：每个朝向 6 帧，第二行是走路。
const framesPerDirection = 6
const trainerSheets = [], trainerSpecs = []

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
    if (!back) paint(side ? 1 : -6, 4, side ? ['122222221','.11111111'] : ['122222222221','111111111111'], ['#1a384e'])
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
    paint(-7, -5, ['...11111111...', '..1444433331..', '.144333333331.', '.133333333331.', '..1333333331..',
      '.133333333331.', '.122222222221.', '.111111111111.'], ['#c6bfb1', '#f6f3ea', '#ffffff'])
  } else if (style === 'wizard') {
    paint(-9, -6, ['..........111.....', '........114431....', '.......1433331....', '......143331.1....', '.....1433331......', '....143355331.....',
      '...14333553331....', '..1433333333321...', '..1555555555551...', '.111111111111111..', '14444333333322221.', '.111111111111111..'],
      ['#2a1c45', '#55388f', '#8a66cc', '#ffd75a'])
  } else if (style === 'pith') {
    paint(-8, -3, ['.....111111.....', '...1144433311...', '..144333333331..', '.13333333333331.', '.12222222222221.',
      '1111111111111111', '1555555555555551', '.11111111111111.'], ['#7d6a3e', '#cdb479', '#efe0a8', '#5f4b2e'])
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
  } else if (style === 'glasses' && side) {
    paint(-2, 8, ['.....111.', '....1...1', '11111...1', '....1...1', '.....111.'], [])
  } else if (style === 'glasses' && direction === 3) {
    paint(-6, 8, ['.1111..1111.', '1....11....1', '1....11....1', '1....11....1', '.1111..1111.'], [])
  } else if (style === 'bun') {
    paint(
      -4,
      -3,
      ['..1111..', '.144431.', '14333331', '13333331', '.122221.', '..3333..'],
      ['#805669', '#c9babb', '#f4e3d1'],
    )
  }
}

function addSheet(spec) {
  const sheet = document.createElement('canvas')
  sheet.width = 24 * 24
  sheet.height = 64
  const g = sheet.getContext('2d')
  paintTrainer(g, spec)
  // 帽子跟着头一起起伏，两行都是第 1、4（走路）或 2、3（站着）帧抬起一格。
  if (spec.hat && !spec.armor)
    for (let row = 0; row < 2; row++)
      for (let col = 0; col < 24; col++) {
        const n = col % framesPerDirection, up = row ? n % 3 === 1 : n === 2 || n === 3
        g.save()
        g.beginPath(); g.rect(col * 24, row * 32, 24, 32); g.clip()
        g.translate(col * 24 + 12, row * 32 + 6 - up)
        gear(g, spec.hat, floor(col / framesPerDirection))
        g.restore()
      }
  trainerSpecs.push(spec)
  return trainerSheets.push(sheet) - 1
}
function loadTrainers() {
  for (let n = 0; n < PEOPLE.length; n++) addSheet(lookOf(n))
}
/** 皮肤、上衣、裤子的颜色：骑在坐骑上时另画的胳膊和腿用（mounts.js）。 */
export function wearColors(look) {
  const s = trainerSpecs[typeof look === 'object' ? look.id : look] || trainerSpecs[0]
  return { skin: s.armor ? s.top[2] : s.skin, shirt: s.top[1], pants: s.skirt ? s.skirt[1] : s.bottom[1] }
}

// ---- 服装（商店里买的衣服）----
// 键名和服务端 shop.OUTFITS 一致。帽子在 gear() 里画。
const OUTFIT_LOOKS = {
  trainer: { hat: 'visor', top0: 'a42c3a', top1: 'd8434a', top2: 'f2564c', bottom0: '2c3b62', bottom1: '3c5288', accent0: 'e9e3d4', accent1: 'ffffff' },
  fisher: { hat: 'bucket', top0: 'c2841a', top1: 'e6b229', top2: 'ffd84a', bottom0: '28465a', bottom1: '386076', accent0: 'fff09a', accent1: 'fff8cf' },
  baker: { hat: 'toque', top0: 'bdb6aa', top1: 'e6e1d6', top2: 'fbf8f0', bottom0: '664636', bottom1: '7d5d48', accent0: 'e0a249', accent1: 'f4c67c' },
  wizard: { hat: 'wizard', top0: '35225a', top1: '52358a', top2: '7550b4', bottom0: '2a1c45', bottom1: '3a2862', accent0: 'f5c94a', accent1: 'fff0a6' },
  explorer: { hat: 'pith', top0: '857042', top1: 'ad9459', top2: 'cbb27a', bottom0: '5a472c', bottom1: '725e3b', accent0: '5c874a', accent1: '7fac5f' },
  knight: { hat: null, top0: '6f7c93', top1: 'a9b6c8', top2: 'eef4fb', bottom0: '474e62', bottom1: '67708a', accent0: 'c43f3a', accent1: 'e8665a', armor: { trim: '#f2b63f', plume: '#e2423f' } },
  festival: { hat: 'flower', top0: '212d66', top1: '314597', top2: '4b66c2', bottom0: '212d66', bottom1: '314597', accent0: 'ee7aa0', accent1: 'ffc2d6' },
}
Object.assign(OUTFIT_LOOKS, {
  rose_dress: {hat:'flower', top0:'923e65',top1:'dc6793',top2:'f5a7c2',bottom0:'923e65',bottom1:'dc6793',accent0:'fff1dc',accent1:'fff7eb',skirt:['#923e65','#e77fa5','#fff1dc']},
  blue_dress: {hat:'bow',top0:'364985',top1:'5884c8',top2:'a4d3ef',bottom0:'364985',bottom1:'5884c8',accent0:'cce6ff',accent1:'f5fbff',skirt:['#263d72','#70a1e0','#d9f1ff']},
  green_dress: {hat:'flower',top0:'36634c',top1:'6a9e65',top2:'bada8a',bottom0:'36634c',bottom1:'6a9e65',accent0:'e5ed9d',accent1:'f5f2b2',skirt:['#396449','#83ae6b','#dced9c']},
  purple_dress: {hat:'bow',top0:'55336b',top1:'8b61ac',top2:'c6a2de',bottom0:'55336b',bottom1:'8b61ac',accent0:'f0b7e2',accent1:'fff0f5',skirt:['#4e315e','#9e71bc','#efd1ed']},
  gold_armor: {hat:null,top0:'a8641f',top1:'e6a637',top2:'ffe39a',bottom0:'6e3b22',bottom1:'955630',accent0:'9f4147',accent1:'ed7867',armor:{trim:'#b8323f',plume:'#7a5bd0'}},
})
// 枫桥镇的人穿的（不在商店里卖）：晨芽生物的白大褂和正装、站长制服、糖饼婆婆的围裙、坐车的爷爷。
Object.assign(OUTFIT_LOOKS, {
  labcoat: {hat:'glasses',top0:'b7c9cd',top1:'e6f1f1',top2:'ffffff',bottom0:'4a6a72',bottom1:'5f838b',accent0:'57b79c',accent1:'8fe0c8'},
  suit: {hat:'none',top0:'2f5a62',top1:'3f7680',top2:'5a98a0',bottom0:'2a3f48',bottom1:'38525c',accent0:'e8f4f2',accent1:'ffffff'},
  conductor: {hat:'conductor',top0:'23344f',top1:'31507a',top2:'4a74a6',bottom0:'23344f',bottom1:'2c4266',accent0:'ffca59',accent1:'ffe89d'},
  granny: {hat:'bun',top0:'7a4a6a',top1:'a8688e',top2:'c98aac',bottom0:'5a3a52',bottom1:'74506a',accent0:'fff6e4',accent1:'ffffff'},
  grandpa: {hat:'beret',top0:'6a4a32',top1:'8f6a48',top2:'b08a62',bottom0:'4a4038',bottom1:'62564a',accent0:'d9b06a',accent1:'f0d9a8'},
})
const dressedIds = new Map()
// 玩家外观（0–7）穿上某套衣服后的精灵图编号。第一次用到时生成，之后直接取缓存。没有这套衣服就是原本的样子。
export function dressed(look, outfit, accessories = {}) {
  const style = OUTFIT_LOOKS[outfit]
  if (!trainerSheets.length || !Number.isInteger(look) || look < 0 || look > 7) return look
  // 戴了头饰就摘掉原来的帽子，不然皇冠会叠在头盔、贝雷帽上面。眼镜不影响帽子。
  const own = PEOPLE[look], bare = !!accessories?.head && accessories.head !== 'heart_glasses'
  if (!style && !(bare && own.hat)) return Object.keys(accessories || {}).length ? {id:look,accessories} : look
  const key = look + ':' + (style ? outfit : '') + (bare ? ':bare' : '')
  if (!dressedIds.has(key)) dressedIds.set(key, addSheet(lookOf(look, style, bare)))
  const id=dressedIds.get(key)
  return Object.keys(accessories || {}).length ? {id,accessories} : id
}

// 坐下、骑乘时双手有别的事：剑和盾背到背上。
export const stowed = costume => typeof costume === 'object' ? { ...costume, stow: true } : costume

// 手持、盾、背饰和头饰在 gear_art.js，跟着这一帧的手和头走。
function costumeLayer(g, costume, direction, layer, bob, pose) {
  if (!costume || typeof costume !== 'object') return
  const {accessories:a={},stow}=costume
  g.save()
  if(direction===2)g.scale(-1,1)
  drawGear(g,a||{},{...pose,direction,layer,bob,stow})
  g.restore()
}
const trainerHeadRows=new Map()
// 正面站着那一格最高的一行（算上帽子）。
const trainerTops=new Map()
function trainerTop(id) {
  if(!trainerTops.has(id)){
    const data=trainerSheets[id].getContext('2d').getImageData(18*24,0,24,32).data
    let n=0
    while(n<24*31&&!data[n*4+3])n++
    trainerTops.set(id,n/24|0)
  }
  return trainerTops.get(id)
}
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
  // 身子这一帧抬起一格没有：走路是第 1、4 帧，站着呼吸是第 2、3 帧。
  const bob=-Number(phase===null?frame===2||frame===3:frame%3===1)
  const pose={walking:phase!==null,frame,time,fist:(hx,hy)=>g.drawImage(trainerSheets[id],col*24+12+hx,(phase===null?0:32)+32+hy,2,2,hx,hy,2,2)}
  costumeLayer(g,costume,direction,'back',bob,pose)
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
  costumeLayer(g,costume,direction,'front',bob,{...pose,headY:typeof costume==='object' && costume.accessories?.head ? trainerHeadRow(id,col,phase!==null) : -25})
  g.restore()
}

function hero(id, x, y, face = 0, phase = null, scale = 1) {
  if (!silhouette) oval(x, y, 6.5 * scale, 1.9 * scale, '#14263455')
  trainerSprite(c, id, x, y, face, phase, c === ctx || c === screen || silhouette ? t : 0, scale)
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
// 过场用的走路长条：同一朝向的每帧按脚底中点对齐，横着排成一张（battle_intro.js 只露一格、逐格平移）。
// 图还没载入时返回 null。tall 是伙伴本身的高度（不含透明边）。
export function walkStrip(id, face, anim = 'Walk', shiny = false) {
  const key = id + anim, src = imgs[key]
  if (!src?.bounds) return null
  const im = shiny ? shinySheet(key) : src
  const [w, h, n] = meta.sprites[key], row = Math.min(mod(8 - face, 8), Math.floor(src.height / h) - 1), cell = w + 8
  const canvas = document.createElement('canvas')
  canvas.width = cell * n; canvas.height = h
  const g = canvas.getContext('2d')
  for (let k = 0; k < n; k++) {
    const { mid, bottom } = stableSpriteAnchor(key, w, h, n, k, row)
    g.save(); g.beginPath(); g.rect(k * cell, 0, cell, h); g.clip()
    g.drawImage(im, k * w, row * h, w, h, k * cell + Math.round(cell / 2 - mid), Math.round(h - bottom), w, h)
    g.restore()
  }
  return { canvas, w: cell, h, n, tall: src.bounds.height }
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
    // 对话头像：从帽顶到围巾。帽子越高缩得越小，脸总在框里。
    const own = typeof id === 'object' ? id.id : id
    const top = Math.max(0, Math.min(trainerTop(own), typeof id === 'object' && id.accessories?.head ? trainerHeadRow(own, 18, false) + 26 : 32))
    const k = Math.min(2.5, 46 / (23 - top))
    trainerSprite(c, id, 24, (32 - top) * k + 2, 0, null, 0, k)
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
    x = w * (photo.at || (photo ? 0.76 : w < 330 ? 0.77 : 0.745)),
    k = photo.k || Math.min(w / 310, h / 248) * 1.08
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
export function photo(canvas, players, votes, rescued, lamp = true) {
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
  if (lamp) sprite('lamp', 151, 157, 0, 'Idle', 1.5, 0)
  c.restore()
  c = ctx
}
// 两张灯塔下的照片（dragon_photo.py）：固定在 t = 0 那一刻，每次打开都一样。
function snapshot(canvas, paint) {
  const previous = c, at = t
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  t = 0
  try { paint() } finally { c = previous; t = at }
}
function lawn(top, colors) {
  for (let i = 0; i < 320; i += 2) {
    const y = top + Math.abs(i - 160) * 0.05 + rnd(i) * 2
    rect(i, y, 2, 174 - y, colors[0])
    rect(i, y, 2, 3, colors[1])
    if (i % 10 === 0) rect(i, y + 6 + rnd(i + 3) * 26, 1, 3, colors[2])
  }
}
// 合照：shot = {looks: [两人当时的样子], fed: 有没有喂过面包}。
export function dragonPhoto(canvas, shot) {
  snapshot(canvas, () => {
    bay(320, 174, { at: 0.5, k: 1.22 })
    lawn(134, ['#4c6b58', '#83a56d', '#b9cc86'])
    // 尾巴上的灯：在它身后照出一圈光。
    glow(160, 122, 46, '#ffd36a')
    const [a, b] = shot.looks.map(p => dressed(p.look, p.outfit, p.accessories))
    sprite('lamp', 160, 159, 0, 'Idle', 2.3, 0)
    hero(a, 108, 161, 0, null, 2)
    hero(b, 212, 161, 0, null, 2)
    if (shot.fed) {
      rect(180, 159, 13, 9, '#5b3b2a')
      rect(181, 158, 11, 9, '#c98a4b')
      rect(182, 158, 9, 3, '#f0bd74')
      rect(184, 158, 1, 3, '#a96a38')
      rect(188, 158, 1, 3, '#a96a38')
    }
  })
}
// 旧照片：主人只有背影，怀里抱着小时候的电龙。
export function oldPhoto(canvas) {
  snapshot(canvas, () => {
    bay(320, 174, { at: 0.36, k: 1.22 })
    lawn(134, ['#5c6458', '#94987a', '#bcb88e'])
    // 横抱在胸前：先画小羊再画背影，一边探出头，另一边露出尾巴尖。
    const lamb = meta.partners.findIndex(p => p.id === 'mareep')
    drawOn(c, () => sprite(lamb, 180, 153, 6, 'Idle', 2.1, 0))
    hero(dressed(4, 'explorer', {}), 178, 161, 4, null, 2)
    c.globalCompositeOperation = 'color'
    rect(0, 0, 320, 174, '#b58a58')
    // 纯黑的描边也褪成深褐色。
    c.globalCompositeOperation = 'lighten'
    rect(0, 0, 320, 174, '#4a3320')
    c.globalCompositeOperation = 'source-over'
    rect(0, 0, 320, 174, '#f3dcae38')
    // 折痕、磨白的边角。
    line(238, 0, 226, 174, '#fff4d866', 1)
    line(0, 52, 320, 47, '#fff4d83d', 1)
    for (const [x, y] of [[0, 0], [320, 0], [0, 174], [320, 174]]) oval(x, y, 20, 13, '#f3e3c2d0')
    for (let i = 0; i < 26; i++) rect(rnd(i) * 320, rnd(i + 40) * 174, 1 + rnd(i + 9) * 2, 1, '#fff4d870')
  })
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
async function loadSheet(key) {
  const im = new Image()
  im.src = './' + key + '.png'
  await im.decode()
  if (meta.sprites[key]) im.bounds = measure(im, ...meta.sprites[key])
  imgs[key] = im
}
const pendingSheets = new Map()
export function loadWild(keys, animations=['Walk','Idle','Sleep']) {
  const sheets = []
  for (const id of keys) {
    for (const anim of animations) {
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
  world.initWorld(data, {sprite, hero, dressed, stowed, wearColors, previewTrainer, tree, house, tower, streetLight, rect, oval, line, glow, bake, drawOn, rnd, imgs, photo, dragonPhoto, oldPhoto, loadWild, sheets: data.sprites})
  await Promise.all([loadTrainers(), loadSheet('tiles'),
    ...['world-houses','world-landscape'].map(key=>loadSheet(key).catch(()=>console.warn('Using fallback scenery',key))),
    ...Object.keys(meta.sprites).filter(k => !k.startsWith('wild_')).map(loadSheet)])
  tiles = imgs.tiles
}
// 野外的缩放（CSS 像素 / 世界像素）：室内按房间大小，室外按画面大小。单座位 draw 和多镜头 drawViews 共用。
const fieldZoom = (s, me, w, h) => s.players[me].region>=meta.field.zones.length ? Math.min(w/278,h/314,3) :
  Math.max(w/780, h/540, Math.min(w/252,h/215,2.85))
// 单座位：整块画布一个镜头，每个世界像素 RESOLUTION 个画布像素。
export function draw(s, me) {
  t = performance.now() / 1000
  const w = board.clientWidth,
    h = board.clientHeight
  zoom = s?.scene.kind === 'field' ? fieldZoom(s, me, w, h) : Math.max(1.25, w / 760, h / 610, Math.min(w / 210, h / 204, 3.25))
  if (W !== Math.ceil(w / zoom) || H !== Math.ceil(h / zoom)) {
    W = Math.ceil(w / zoom)
    H = Math.ceil(h / zoom)
    board.width = W * RESOLUTION
    board.height = H * RESOLUTION
    ctx.scale(RESOLUTION, RESOLUTION)
    ctx.imageSmoothingEnabled = false
  }
  c = ctx
  if (s?.scene.kind === 'field') world.draw(ctx, s, me, W, H, t)
  else if (s?.fight) rect(0, 0, W, H, '#132b33')
  else bay(W, H)
}
// 多镜头：一块画布上画几个座位的镜头（同屏的合屏、分屏）。list 每项 {s, me, rect, cam}：
//   s / me：这个座位的状态和座位号（每个镜头用自己座位的状态，服务端按座位裁剪）；
//   rect：[x, y, w, h]，画布上的位置（CSS 像素），不给就是整块；每块按 fieldZoom 各算缩放（室内、室外可以不同）；
//   cam：原样交给 world.drawView（split / clip / center / tags / prompts / focus / target，见那里）。
// 状态按 list 的顺序交给 world.frame：同一个东西出现在几份状态里时以后面的为准，调用方把最新收到的状态放最后。
// 画的顺序（谁压在上面）和收到的先后不一样时，每项给 at（收到的时刻）：交给 frame 时按 at 从早到晚排，画仍按 list 的顺序。
// 只画野外；now 可以注入（秒），缺省取 performance.now()。
export function drawViews(list, now = performance.now() / 1000) {
  t = now
  const w = board.clientWidth, h = board.clientHeight
  const views = list.filter(v => v.s?.scene.kind === 'field').map(v => {
    const [x, y, vw, vh] = v.rect || [0, 0, w, h]
    return { ...v, x, y, vw, vh, z: fieldZoom(v.s, v.me, vw, vh) }
  })
  // 画布分辨率按最小的缩放定：每个镜头的每个世界像素都至少 RESOLUTION 个画布像素（缩放不到 1 的小镜头不再加大画布）。
  const k = RESOLUTION / Math.max(1, Math.min(...views.map(v => v.z), 3))
  const bw = Math.ceil(w * k), bh = Math.ceil(h * k)
  if (board.width !== bw || board.height !== bh) {
    board.width = bw
    board.height = bh
    // 画布换了尺寸，变换也清掉了：下次单座位 draw 重新设。
    W = H = undefined
  }
  c = ctx
  // 中途出错也要配平 save/restore，不然裁剪区和状态栈一帧帧叠上去（评审 N5）。
  ctx.save()
  try {
    ctx.setTransform(1, 0, 0, 1, 0, 0)
    ctx.clearRect(0, 0, bw, bh)
    ctx.imageSmoothingEnabled = false
    world.frame(t, views.some(v => v.at != null) ? [...views].sort((a, b) => (a.at ?? 0) - (b.at ?? 0)) : views)
    views.forEach((v, n) => {
      // 镜头的左上角取整到画布像素：地形块的边落在整像素上，块和块之间不会透出细缝。
      const ox = Math.round(v.x * k), oy = Math.round(v.y * k), s = k * v.z
      const vw = Math.ceil(v.vw / v.z), vh = Math.ceil(v.vh / v.z)
      ctx.save()
      try {
        ctx.setTransform(1, 0, 0, 1, 0, 0)
        ctx.beginPath()
        ctx.rect(ox, oy, Math.round((v.x + v.vw) * k) - ox, Math.round((v.y + v.vh) * k) - oy)
        ctx.clip()
        const sharp = Math.abs(s - RESOLUTION) < 1e-6
        if (sharp && !v.cam?.clip) {
          ctx.setTransform(s, 0, 0, s, ox, oy)
          world.drawView(ctx, v.s, v.me, vw, vh, t, v.cam)
        } else {
          // 缩放比别的镜头大（分屏时一边室内一边室外）：每世界像素不是整数个画布像素，直接画地形块之间会有缝。
          // 要裁的镜头（合屏的 2P）也走这里：斜着的裁切边会让几百次贴图每次都过一遍遮罩，显卡时间翻两三倍；先不裁画好，贴的时候只裁一次。
          // 先按单座位的分辨率（RESOLUTION）画到这个镜头自己的离屏画布，再整张贴上来（和 iframe 画布被 CSS 放大一样）。
          const off = (spare[n] ||= document.createElement('canvas'))
          if (off.width !== vw * RESOLUTION || off.height !== vh * RESOLUTION) {
            off.width = vw * RESOLUTION
            off.height = vh * RESOLUTION
          }
          const g = off.getContext('2d')
          g.setTransform(RESOLUTION, 0, 0, RESOLUTION, 0, 0)
          g.clearRect(0, 0, vw, vh)
          g.imageSmoothingEnabled = false
          c = screen = g
          let poly = null
          try { poly = world.drawView(g, v.s, v.me, vw, vh, t, v.cam && { ...v.cam, defer: true }) }
          // 画到一半出错：没收回的裁切和透明度会留在这张画布上，清空重来，免得后面每一帧都带着。
          catch (e) { off.width = off.width; throw e } finally { c = ctx; screen = null }
          if (poly) {
            ctx.setTransform(s, 0, 0, s, ox, oy)
            world.clipTo(ctx, poly)
            ctx.setTransform(1, 0, 0, 1, 0, 0)
          }
          if (sharp) ctx.drawImage(off, ox, oy)
          else ctx.drawImage(off, ox, oy, vw * v.z * k, vh * v.z * k)
        }
      } finally { ctx.restore() }
    })
  } finally { ctx.restore() }
}
// drawViews 里缩放不同的镜头各用一块离屏画布（按 list 里的位置）。
// screen：正在当作屏幕画的离屏画布，人物待机动画照常走（不是取轮廓用的临时画布，评审 N1）。
const spare = []
let screen = null

