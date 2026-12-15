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
function sprite(id, x, y, face = 0, anim = 'Idle', scale = 1, phase = t) {
  const key = id + anim,
    im = imgs[key]
  if (!im?.bounds) return
  const [w, h, n] = meta.sprites[key],
    k = floor(phase * (anim === 'Idle' ? 6 : 10)) % n
  const { bottom, mid, width } = im.bounds
  oval(x, y, Math.min(10, width * 0.42) * scale, 2.4 * scale, '#18273950')
  c.drawImage(
    im,
    k * w,
    mod(8 - face, 8) * h,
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
  if (style === 'cap') {
    const reds = ['#ac3946', '#ed5548', '#ff8861', '#fff1c6']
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
      reds,
    )
    if (back) paint(-3, 3, ['.1111.', '155551', '111111'], reds)
    else {
      paint(side ? 2 : -2, 0, ['.55.', '5555', '5555', '.55.'], reds)
      paint(
        side ? 0 : -7,
        4,
        [
          side ? '..1111111.' : '.111111111111.',
          side ? '1333333331' : '13333333333331',
          side ? '122222211.' : '12222222222221',
          side ? '.111111...' : '.111111111111.',
        ],
        reds,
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

async function loadTrainers() {
  const atlas = new Image()
  atlas.src = trainerAtlas
  await atlas.decode()
  for (const { base, hat, palette } of travellerLooks) {
    const sheet = document.createElement('canvas')
    sheet.width = 24 * 24
    sheet.height = 64
    const g = sheet.getContext('2d')
    for (let col = 0; col < 24; col++)
      g.drawImage(atlas, col * 16, base * 64, 16, 64, col * 24 + 4, 0, 16, 64)
    if (palette) {
      // Apply the outfit once at load. A frame is a single drawImage during play.
      const colors = new Map(
        Object.entries(palette).map(([src, dest]) => [parseInt(src, 16), parseInt(dest, 16)]),
      )
      const pixels = g.getImageData(0, 0, sheet.width, sheet.height)
      const data = pixels.data
      for (let i = 0; i < data.length; i += 4) {
        const mapped = colors.get((data[i] << 16) | (data[i + 1] << 8) | data[i + 2])
        if (mapped === undefined) continue
        data[i] = mapped >> 16
        data[i + 1] = (mapped >> 8) & 255
        data[i + 2] = mapped & 255
      }
      g.putImageData(pixels, 0, 0)
      // Align each accessory with the original bob, including the reverse phase on front steps.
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
    trainerSheets.push(sheet)
  }
}

function trainerSprite(g, id, x, y, face = 0, phase = null, time = 0, scale = 1) {
  // Direction order in the sheets: right, up, left, down. Diagonals retain
  // sideways steps, while the room still accepts all eight movement directions.
  const direction = [3, 2, 2, 2, 1, 0, 0, 0][face]
  const frame = floor(phase ?? (time ? time * 4 + id * 1.5 : 0)) % framesPerDirection
  const col = direction * framesPerDirection + frame
  const w = 24 * scale,
    h = 32 * scale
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
}

function hero(id, x, y, face = 0, phase = null, scale = 1) {
  oval(x, y, 6.5 * scale, 1.9 * scale, '#14263455')
  trainerSprite(c, id, x, y, face, phase, c === ctx ? t : 0, scale)
}
export function previewTrainer(canvas, id, step = null) {
  const g = canvas.getContext('2d')
  g.imageSmoothingEnabled = false
  g.clearRect(0, 0, canvas.width, canvas.height)
  trainerSprite(g, id, 28, 54, 0, step, 0, 2)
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
    const height = [25, 24, 23, 23, 23, 22, 22, 22, 22, 26][id]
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
export function photo(canvas, players, votes) {
  c = canvas.getContext('2d')
  c.imageSmoothingEnabled = false
  bay(320, 174, true)
  rect(0, 152, 320, 22, '#183844')
  const wide = votes[0] !== votes[1]
  const includeChair = votes.includes(1)
  c.save()
  c.translate(wide ? -8 : includeChair ? -22 : 14, 0)
  if (includeChair) {
    c.save()
    c.translate(282, 160)
    c.scale(1.7, 1.7)
    chair(0, 0)
    oval(0, -12, 3, 3, '#ee4d42')
    rect(0, -17, 3, 2, '#87be60')
    c.restore()
  }
  hero(players[0].look, 113, 155, 0, null, 2)
  hero(players[1].look, 160, 155, 0, null, 2)
  sprite(players[0].owned[0], 81, 159, 0, 'Idle', 1.6)
  sprite(players[1].owned[0], 190, 159, 0, 'Idle', 1.6)
  sprite('lamp', 238, 161, 0, 'Idle', 1.5)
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
function tree(x, y, k = 1) {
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
      rect(dx + i, dy - r, 1, 2 * r + 2, '#223636')
      rect(dx + i, dy - r, 1, r * 1.7 + 1, '#275141')
      rect(dx + i, dy - r, 1, r * 1.35, '#367452')
      rect(dx + i, dy - r, 1, r * 0.74, '#639346')
      if (i < w * 0.42) rect(dx + i, dy - r, 1, r * 0.35, '#98b64b')
    }
    for (let j = 0; j < 21; j++) {
      const u = dx + floor((rnd(j + dy + x) - 0.5) * w * 1.38),
        v = dy + floor((rnd(j + dx + y) - 0.64) * w)
      rect(u, v, 2, 2, j % 3 ? '#30624799' : '#bacb55bb')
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
function town() {
  terrain = document.createElement('canvas')
  terrain.width = 768
  terrain.height = 460
  c = terrain.getContext('2d')
  c.imageSmoothingEnabled = false
  const sand = ['#ae835a', '#c59866', '#d1aa74', '#d8b37d', '#e2be86']
  const lawn = ['#558053', '#73924f', '#839f50', '#90a954', '#a2b14e']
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
const followerScale = 0.4
let lastTime = 0
function world(s, me) {
  const a = s.scene,
    walk = ['walk', 'split'].includes(a.kind)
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
    Math.max(0, Math.round(b.y - H * (walk ? 0.5 : 0.4))),
  ]
  c.save()
  c.translate(-cam[0], -cam[1])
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
  else sprite('lamp', 570, 134, 6)
  hero(8, 243, 146)
  if (s.marill) sprite('marill', s.atPier ? 542 : 602, (s.atPier ? 369 : 380) + sin(t * 4) * 2)
  if (s.granny) hero(9, 146, 289)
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
      () => hero(p.look, x, y, moving ? face : walk ? p.face : 0, moving ? gait : null),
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
  if (s.storm || s.dusk)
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
    rect(0, 0, W, H, '#50245445')
    glow(608 - cam[0], 50 - cam[1], 105, '#ffdc7c9e')
    for (let i = 0; i < 50; i++)
      rect(rnd(i) * W + sin(i + t) * 6, rnd(i + 3) * H + sin(3 * i + t) * 5, 1, 1, '#fff69c')
  }
}
export function position(x, y, goal) {
  const u = floor(x / zoom) + cam[0],
    v = floor(y / zoom) + cam[1]
  const [gx, gy] = meta.places[goal]
  if (Math.abs(u - gx) < 32 && v >= gy - 66 && v < gy + 14) return 'goal'
  const idx = meta.blocks.findIndex(([l, t, r, b]) => u >= l && u <= r && v >= t && v <= b)
  if (idx >= 0) {
    const key = ['lab', 'light', 'shed', 'tree', 'bell'][idx]
    return key === goal ? 'goal' : meta.places[key].slice(0, 2)
  }
  if (u < 55 || u > 714 || v < 64 || (v > 324 && !(u >= 507 && u <= 550 && v <= 403))) return null
  return [u, v]
}
export async function init(data) {
  meta = data
  await Promise.all([
    loadTrainers(),
    ...['tiles', ...Object.keys(meta.sprites)].map(async (key) => {
      let im = (imgs[key] = new Image())
      im.src = './' + key + '.png'
      await im.decode()
      if (meta.sprites[key]) im.bounds = measure(im, ...meta.sprites[key])
    }),
  ])
  tiles = imgs.tiles
  town()
}
export function draw(s, me) {
  t = performance.now() / 1000
  const w = board.clientWidth,
    h = board.clientHeight
  zoom = Math.max(1.25, w / 760, h / 610, Math.min(w / 210, h / 204, 3.25))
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
  if (!s || ['lobby', 'photo', 'end'].includes(s.scene.kind)) {
    actors = []
    bay(W, H)
  } else if (s.fight) rect(0, 0, W, H, '#132b33')
  else {
    world(s, me)
  }
}

// Modern Interiors Free v2.2 by LimeZu. Non-commercial use only. Generated by pack_trainers.cjs.
const trainerAtlas =
  'data:,'
