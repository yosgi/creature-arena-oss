// 固定调色板：每种材质一条 6 级色阶（0 最暗 → 5 最亮）。
// 色阶不是简单地加黑加白：暗部色相往冷色（蓝紫，约 225°）偏、亮部往暖色（黄，约 55°）偏，
// 暗部略加饱和、亮部略减饱和，像素画常用的「hue shifting」。
// 纯函数、不碰 DOM，node 里可以直接测（test_terrain_art.py）。
// 每片野外的外观（regions.py 的 look）里的 land / water / rock / boulder / crystal 决定基色，
// 所以各区域保持原来的主色调，只是有了统一的明暗层次。

export const STEPS = 6

export function parseHex(hex) {
  const h = hex.replace('#', '')
  return [0, 2, 4].map(i => parseInt(h.slice(i, i + 2), 16))
}
export function toHex([r, g, b]) {
  return '#' + [r, g, b].map(v => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, '0')).join('')
}
export function rgbToHsl([r, g, b]) {
  r /= 255; g /= 255; b /= 255
  const max = Math.max(r, g, b), min = Math.min(r, g, b), l = (max + min) / 2
  if (max === min) return [0, 0, l]
  const d = max - min, s = l > .5 ? d / (2 - max - min) : d / (max + min)
  let h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4
  return [h * 60, s, l]
}
export function hslToRgb([h, s, l]) {
  h = ((h % 360) + 360) % 360 / 360
  if (s === 0) return [l * 255, l * 255, l * 255].map(Math.round)
  const q = l < .5 ? l * (1 + s) : l + s - l * s, p = 2 * l - q
  const f = t => {
    t = (t + 1) % 1
    return t < 1 / 6 ? p + (q - p) * 6 * t : t < .5 ? q : t < 2 / 3 ? p + (q - p) * (2 / 3 - t) * 6 : p
  }
  return [f(h + 1 / 3), f(h), f(h - 1 / 3)].map(v => Math.round(v * 255))
}
// 感知亮度（Rec. 709），测试用来检查色阶单调变亮。
export function luma([r, g, b]) { return .2126 * r + .7152 * g + .0722 * b }

// 色相沿最短方向朝 target 转，最多转 amount 度（不会转过头）。
export function hueToward(h, target, amount) {
  let d = ((target - h + 540) % 360) - 180
  return h + Math.sign(d) * Math.min(Math.abs(d), amount)
}

export const COOL = 228, WARM = 52
// 生成色阶：base 放在第 at 级；每往暗一级亮度降 dark、色相往冷色转 shift 度；往亮一级亮度升 light、色相往暖色转。
export function ramp(hex, { at = 3, dark = .085, light = .07, shift = 9, sat = .06, n = STEPS } = {}) {
  const [h, s, l] = rgbToHsl(parseHex(hex))
  const out = []
  for (let i = 0; i < n; i++) {
    const k = i - at
    let hh = h, ss = s, ll = l
    if (k < 0) {
      hh = hueToward(h, COOL, shift * -k)
      // 暖色（橙、黄、红）的暗部往冷色转时会先经过红色，再加饱和就发脏发艳；暖色暗部不加饱和。
      const warm = h < 70 || h > 300
      ss = Math.min(1, s + sat * -k * (s > .08 ? 1 : .3) * (warm ? 0 : 1))
      ll = l - dark * -k
    } else if (k > 0) {
      hh = hueToward(h, WARM, shift * k)
      ss = Math.max(0, s - sat * .6 * k)
      ll = l + light * k
    }
    out.push(hslToRgb([hh, ss, Math.max(.04, Math.min(.97, ll))]))
  }
  return out
}

// 两色按比例混合（a 占 1-k）。
export function mix(a, b, k) {
  const A = parseHex(a), B = parseHex(b)
  return toHex(A.map((v, i) => v + (B[i] - v) * k))
}
// 调整 HSL：色相加 dh、饱和度乘 ks、亮度加 dl。
export function adjust(hex, dh = 0, ks = 1, dl = 0) {
  const [h, s, l] = rgbToHsl(parseHex(hex))
  return toHex(hslToRgb([h + dh, Math.max(0, Math.min(1, s * ks)), Math.max(0, Math.min(1, l + dl))]))
}

// 固定材质基色（各区域共用，和区域主色混一点，免得跳色）。
export const BASE = {
  dirt: '#d6ae76', cobble: '#c3bdb1', sand: '#e6cd92', snow: '#e4eef1', lava: '#ee6a24', crust: '#4b3434',
  wood: '#a86c40', foliage: '#3b7a3c', pine: '#2f5f55', maple: '#d2672f', bark: '#6b4634',
  roofRed: '#c4553c', roofBlue: '#4d6f9c', roofGreen: '#4f8a5a', mud: '#8a7050',
}
// 花、果、贝壳之类的点缀色：不走色阶，直接取色。
export const ACCENTS = ['#fffbe8', '#ff8a6b', '#f8cd47', '#cca1ee', '#9fd6ff', '#ffd2e4']

const sandy = hex => {
  const [h, s, l] = rgbToHsl(parseHex(hex))
  return h > 22 && h < 58 && l > .58 && s > .3
}

// 一片野外的全部色阶和材质选择。look 是 regions.zone_look 下发的外观属性。
export function zonePalette(look = {}) {
  const land = look.land || '#9cc76e'
  const water = look.water || '#3c99a6'
  const rock = look.rock || '#806857'
  const boulder = look.boulder || '#8e7356'
  const lava = !!look.lava
  // 地面材质：雪 / 沙 / 碎石土 / 草。
  // 沙地只认海边或岩石区里偏沙色的地面；小镇、草原里偏黄的地面是枯草，仍按草地画。
  const ground = look.frost ? 'snow' : sandy(land) && (look.soil || look.coast) ? 'sand' : look.soil ? 'soil' : 'grass'
  const town = ['tide', 'station', 'lane', 'canals', 'belfry'].includes(look.decor)
  const p = {
    ground,
    // 小镇的路铺石板，野外是土路。
    path: ground === 'sand' ? 'packed' : town ? 'cobble' : 'dirt',
    // 海边（非熔岩）的陆地靠水两格铺沙滩；湖边一格。
    beach: !lava && ground !== 'sand' && ground !== 'snow' && (look.coast ? 2 : look.pond === 'lily' ? 1 : 0),
    lava,
    ramps: {},
  }
  const r = p.ramps
  r.ground = ground === 'snow' ? ramp(mix(BASE.snow, land, .25), { at: 4, dark: .07, light: .035, shift: 6 })
    // 偏灰的草地（如枫桥镇）稍微提一点饱和度，免得发灰发白。
    : ramp(rgbToHsl(parseHex(land))[1] < .35 && ground === 'grass' ? adjust(land, 0, 1.18) : land, { at: 3, light: .058 })
  // 草的「茂盛」和「干枯」两个变体：高草丛用茂盛的，路边磨损处用干的。
  // 茂盛草只比地面深一点点、色相几乎不变；雪地上是落了雪的枯草，基色仍接近雪白。
  r.lush = ground === 'snow' ? ramp(mix(BASE.snow, '#a9bfb6', .3), { at: 4, dark: .085, light: .03, shift: 6 })
    : ramp(adjust(r.ground ? toHex(r.ground[3]) : land, 2, 1, -.02), { at: 3, light: .055 })
  r.dry = ramp(mix(land, '#d8c17a', .35), { at: 3 })
  r.forest = ramp(adjust(land, 4, 1.05, -.13), { at: 3, shift: 11 })
  // 三种路面的基色和色阶参数；实际用的那一种下面再按和地面的反差校正一次。
  const pathSpec = {
    dirt: [ground === 'snow' ? mix(BASE.dirt, BASE.snow, .42) : mix(BASE.dirt, land, .12), { at: 3, dark: .075, sat: .04 }],
    // 沙地上的路：压实的沙，比沙地暗、少一点黄。
    packed: [adjust(land, -2, .9, -.045), { at: 3, light: .05, dark: .06, shift: 6 }],
    cobble: [mix(BASE.cobble, land, .06), { at: 3, dark: .11, light: .055, shift: 8, sat: .03 }],
  }
  for (const k in pathSpec) r[k] = ramp(...pathSpec[k])
  // 路是找出口的主要线索，和地面要拉开距离：中间级的 RGB 距离不低于旧版（统一 #e6be79 路面）反差的九成，
  // 且在 [36, 90] 之间。不够就整条色阶朝远离地面的方向调亮度（路本来比地面亮就再亮，暗就再暗；到头了换方向）。
  {
    const dist = (a, b) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2])
    const g = r.ground[3], target = Math.max(36, Math.min(90, .9 * dist(parseHex('#e6be79'), parseHex(land))))
    const [base, opts] = pathSpec[p.path]
    let flipped = false, dir = luma(r[p.path][3]) >= luma(g) && p.path !== 'packed' ? 1 : -1
    for (let n = 1; n <= 30 && dist(r[p.path][3], g) < target; n++) {
      const next = ramp(adjust(base, 0, 1, dir * .01 * n), opts)
      if (dist(next[3], g) <= dist(r[p.path][3], g) && n > 3 && !flipped) { dir = -dir; n = 0; flipped = true; continue }
      r[p.path] = next
    }
  }
  r.sand = ramp(ground === 'sand' ? land : mix(BASE.sand, land, .12), { at: 3, light: .05, dark: .07, sat: .02, shift: 7 })
  r.mud = ramp(mix(BASE.mud, land, .3), { at: 3 })
  r.shore = p.beach ? r.sand : lava ? ramp(BASE.crust, { at: 3, light: .09 }) : r.mud
  r.shallow = lava ? ramp(BASE.lava, { at: 3, light: .09, shift: 14 }) : ramp(adjust(water, 0, 1, .05), { at: 3, light: .08, shift: 6 })
  r.deep = lava ? ramp(adjust(water, -4, 1.05, -.04), { at: 3, shift: 10 }) : ramp(adjust(water, 6, 1.06, -.065), { at: 3, shift: 6 })
  r.cliff = ramp(rock, { at: 3, light: .08 })
  r.boulder = ramp(boulder, { at: 3, light: .08 })
  r.snow = ramp(BASE.snow, { at: 4, dark: .07, light: .035, shift: 6 })
  r.lava = ramp(BASE.lava, { at: 3, light: .09, shift: 14 })
  r.wood = ramp(BASE.wood, { at: 3 })
  r.bark = ramp(mix(BASE.bark, rock, .15), { at: 3, light: .08 })
  // 树冠：基色放在第 2 级，往亮的三级一路偏黄绿，阴影偏青。
  r.foliage = ramp(mix(BASE.foliage, land, .1), { at: 2, dark: .085, light: .09, shift: 15, sat: .05 })
  r.pine = ramp(mix(BASE.pine, land, .12), { at: 2, dark: .065, light: .075, shift: 12 })
  r.maple = ramp(BASE.maple, { at: 2, dark: .085, light: .075, shift: 10 })
  r.crystal = ramp(look.crystal || '#bacad7', { at: 3, light: .08, shift: 6 })
  r.roofRed = ramp(BASE.roofRed, { at: 3 })
  r.roofBlue = ramp(BASE.roofBlue, { at: 3 })
  r.roofGreen = ramp(BASE.roofGreen, { at: 3 })
  // 小地图用的代表色（每种材质的中间级）。
  p.swatch = k => toHex(r[k][3])
  return p
}
