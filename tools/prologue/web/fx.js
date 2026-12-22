// fx.js —— 野外画面的轻量特效层：昼夜光照、雨、脚步扬尘、落叶、草摆动、精灵弹跳。
// 纯 canvas 2D，无依赖。风格与 art.js 一致：硬边像素、分档的光圈，不用模糊。
//
// 约定：
// - 所有坐标都是"世界像素"（与 field.js 的 view / map 相同）。调用时 ctx 已经 translate(-view.x,-view.y)，
//   也就是和 field.js 里 life.light(...) 同一个位置。
// - 每帧不分配对象：粒子用定长 TypedArray 池（上限约 300），光照精灵只在第一次用到时预渲染。
// - 画质 'low' | 'high'。createFx 时按设备自动选；把每帧耗时喂给 fx.frame(ms)，持续超过 20 ms 会自动降到 low。

const TAU = Math.PI * 2

// 可复现的随机数（mulberry32），同一个 seed 画出的雨和尘土一样，方便截图对比。
function rng(seed) {
  let a = seed >>> 0 || 1
  return () => {
    a = (a + 0x6d2b79f5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}

// 把整数 id 散列成 0..1 的相位，让每只精灵的弹跳节奏错开。
function phaseOf(id) {
  let h = (typeof id === 'number' ? id : String(id).split('').reduce((s, ch) => s * 31 + ch.charCodeAt(0), 7)) | 0
  h = Math.imul(h ^ (h >>> 16), 0x45d9f3b)
  h = Math.imul(h ^ (h >>> 16), 0x45d9f3b)
  return ((h ^ (h >>> 16)) >>> 0) / 4294967296
}

// 设备默认画质：小屏、少核、省流量或"减少动态效果"时从 low 开始，其余从 high 开始。
export function detectQuality(win = typeof window !== 'undefined' ? window : null) {
  if (!win) return 'high'
  const nav = win.navigator || {}
  const short = Math.min(win.innerWidth || 0, win.innerHeight || 0)
  const coarse = !!win.matchMedia?.('(pointer: coarse)').matches
  const reduced = !!win.matchMedia?.('(prefers-reduced-motion: reduce)').matches
  const cores = nav.hardwareConcurrency || 8
  const memory = nav.deviceMemory || 8
  const saveData = !!nav.connection?.saveData
  if (reduced || saveData || cores <= 4 || memory <= 4) return 'low'
  if (short && short < 600 && coarse) return 'low'
  return 'high'
}

// 按 life.light 的规则从 map.buildings 生成光源（窗户、灯塔、路灯），世界坐标。
// 结果可以缓存到换区域为止：建筑不会动。
export function buildingLights(buildings, tile = 24) {
  const out = []
  for (const [i, j, kind] of buildings || []) {
    const u = i * tile + 12, v = j * tile + 21
    if (kind === 'light') out.push({ x: u, y: v - 72, r: 54, color: '#fff27d' })
    else if (kind === 'red' || kind === 'blue') {
      out.push({ x: u - 27, y: v - 20, r: 30, color: '#ffbd52' }, { x: u + 27, y: v - 20, r: 30, color: '#ffbd52' })
      out.push({ x: u - 54, y: v - 23, r: 40, color: '#ffc768', flicker: true }) // 门口路灯
    } else if (kind === 'clocktower') out.push({ x: u, y: v - 78, r: 26, color: '#f2ead8' }) // 停摆的钟面在雾里泛白
    else if (kind === 'mill' || kind === 'cave' || kind === 'wreck' || kind === 'elder_tree' || kind === 'bay_hut') continue // 渔屋的光跟着火走，见 bay.js
    else out.push({ x: u, y: v - 18, r: 34, color: '#ffb24b' })
  }
  return out
}

// 时间 → 暮色/夜色强度，与 life.light 保持同一条曲线，换过去画面不会突变。
function skyAt(minutes) {
  const hour = (minutes ?? 720) / 60
  const twilight = Math.max(0, 1 - Math.min(Math.abs(hour - 6), Math.abs(hour - 18)) / 2)
  const night = Math.min(1, Math.max(0, (Math.abs(hour - 12) - 5) / 2))
  return { twilight, night }
}

// 粒子种类
const DUST = 0, SPLASH = 1, LEAF = 2, SPARK = 3
const LEAF_COLORS = ['#7fb24a', '#a9cf5c', '#e0a43c', '#d8693b']
const DUST_COLOR = '#efe2bd', SPLASH_COLOR = '#d7f2ff', SPARK_COLOR = '#fff2a4'

export function createFx({ seed = 1, quality = null, maxParticles = 300, onQuality = null } = {}) {
  const random = rng(seed)
  let level = quality === 'low' || quality === 'high' ? quality : detectQuality()
  let auto = quality == null || quality === 'auto'

  // ---- 粒子池（结构数组，固定容量，不产生垃圾）----
  const N = Math.max(32, Math.min(600, maxParticles | 0))
  const px = new Float32Array(N), py = new Float32Array(N), vx = new Float32Array(N), vy = new Float32Array(N)
  const life = new Float32Array(N), span = new Float32Array(N), size = new Float32Array(N)
  const kind = new Uint8Array(N), tint = new Uint8Array(N)
  // 每个粒子记下生在哪片区域（tag 设定，之后生的都记这个）：多个镜头看不同区域时，各画各区域的粒子。
  const zone = new Int32Array(N)
  let alive = 0 // 活着的粒子都在 [0, alive)，死掉的和末尾交换
  let mark = 0

  function spawn(k, x, y, sx, sy, ttl, sz, c = 0) {
    // 低画质只用一半容量；满了就覆盖最老的那一格之外的随机一格，避免无限增长。
    const cap = level === 'low' ? N >> 1 : N
    let i = alive
    if (alive >= cap) i = (random() * cap) | 0
    else alive++
    px[i] = x; py[i] = y; vx[i] = sx; vy[i] = sy
    life[i] = 0; span[i] = ttl; size[i] = sz; kind[i] = k; tint[i] = c; zone[i] = mark
  }
  function kill(i) {
    const j = --alive
    if (i === j) return
    px[i] = px[j]; py[i] = py[j]; vx[i] = vx[j]; vy[i] = vy[j]
    life[i] = life[j]; span[i] = span[j]; size[i] = size[j]; kind[i] = kind[j]; tint[i] = tint[j]; zone[i] = zone[j]
  }

  // ---- 雨滴池：独立于粒子池，按强度保留前 n 个 ----
  const RN = 240
  const rx = new Float32Array(RN), ry = new Float32Array(RN), rv = new Float32Array(RN), rEnd = new Float32Array(RN)
  let rainSeeded = false, rainAmount = 0

  // ---- 光照：低分辨率光照图 + 预渲染光圈 ----
  const sprites = new Map() // key → canvas
  let lightmap = null, lctx = null
  function makeCanvas(w, h) {
    if (typeof OffscreenCanvas !== 'undefined') return new OffscreenCanvas(w, h)
    const c = document.createElement('canvas')
    c.width = w; c.height = h
    return c
  }
  // 分档光圈：5 个同心圆叠出硬边台阶，像素风；只在第一次用到某个 (颜色, 半径档) 时画一次。
  function lightSprite(color, r) {
    const key = color + '|' + r
    let s = sprites.get(key)
    if (s) return s
    if (sprites.size >= 64) sprites.delete(sprites.keys().next().value)
    const d = r * 2 + 2
    s = makeCanvas(d, d)
    const g = s.getContext('2d')
    g.imageSmoothingEnabled = false
    g.fillStyle = color
    const steps = 5
    for (let k = 0; k < steps; k++) {
      const rr = Math.max(1, Math.round(r * (1 - k / steps)))
      g.globalAlpha = 0.28
      g.beginPath()
      g.arc(r + 1, r + 1, rr, 0, TAU)
      g.fill()
    }
    sprites.set(key, s)
    return s
  }

  // 每帧耗时监控：指数平均超过 20 ms 持续约半秒就降档；低档下持续 5 秒低于 9 ms 再升回来（仅自动模式）。
  let avg = 0, slow = 0, fast = 0
  function setQuality(q, fromAuto = false) {
    if (q !== 'low' && q !== 'high') return level
    if (!fromAuto) auto = false
    if (q === level) return level
    level = q
    if (level === 'low' && alive > N >> 1) alive = N >> 1
    lightmap = null // 换分辨率，下次重建
    onQuality?.(level)
    return level
  }

  const api = {
    get quality() { return level },
    get auto() { return auto },
    setQuality(q) {
      if (q === 'auto') { auto = true; return level }
      return setQuality(q)
    },
    // 把本帧总耗时（ms，含游戏自己的绘制）喂进来；返回当前画质。
    frame(ms) {
      if (!(ms >= 0) || ms > 250) return level // 切后台回来的长帧不算
      avg = avg ? avg * 0.9 + ms * 0.1 : ms
      if (!auto) return level
      if (level === 'high') {
        slow = avg > 20 ? slow + 1 : 0
        if (slow > 30) { slow = 0; setQuality('low', true) }
      } else {
        fast = avg < 9 ? fast + 1 : 0
        if (fast > 300) { fast = 0; setQuality('high', true) }
      }
      return level
    },

    // 昼夜光照。view = {x,y,w,h}（世界坐标），lights = [{x,y,r,color,flicker?}]。
    // 做法：小光照图先铺夜色，再用 destination-out 把光源处"挖亮"，最后一次性贴回主画布；
    // 高画质再用 'screen' 叠一层暖色光晕。整帧只有 1 次大图绘制 + 每个光源 1~2 次小图绘制，没有逐像素循环。
    lighting(ctx, view, { minutes = 720, rain = 0, indoor = false, lights = [], t = performance.now() / 1000, sky = null } = {}) {
      // sky：指定天色 {twilight, night}，不按钟点算（赤岩谷的旧村子里总是傍晚）。
      const { twilight, night } = sky || skyAt(minutes)
      const gloom = Math.min(1, rain) * 0.35
      const dark = indoor ? night * 0.25 : Math.min(0.8, night * 0.56 + gloom * 0.3)
      if (twilight > 0.01 && !indoor) {
        ctx.save()
        ctx.globalAlpha = twilight * 0.2
        ctx.fillStyle = '#fa8151'
        ctx.fillRect(view.x, view.y, view.w, view.h)
        ctx.restore()
      }
      if (dark < 0.02) return
      const scale = level === 'low' ? 4 : 2 // 每个光照图像素 = 几个世界像素
      const lw = Math.ceil(view.w / scale) + 1, lh = Math.ceil(view.h / scale) + 1
      if (!lightmap || lightmap.width < lw || lightmap.height < lh || lightmap.width > lw * 1.5) {
        lightmap = makeCanvas(lw, lh)
        lctx = lightmap.getContext('2d')
        lctx.imageSmoothingEnabled = false
      }
      // 光照图跟着世界网格对齐，镜头移动时光圈边缘不闪。
      const ox = Math.floor(view.x / scale) * scale, oy = Math.floor(view.y / scale) * scale
      lctx.globalCompositeOperation = 'copy'
      lctx.globalAlpha = 1
      lctx.fillStyle = indoor ? '#1d1838' : rain > 0.3 ? '#101a3a' : '#141344'
      lctx.fillRect(0, 0, lw, lh)
      lctx.globalCompositeOperation = 'destination-out'
      const visible = []
      for (let i = 0; i < lights.length; i++) {
        const L = lights[i]
        let r = L.r || 32
        if (L.flicker && level === 'high') r += Math.sin(t * 9 + L.x * 0.7) > 0.6 ? -2 : 0
        if (L.x + r < view.x || L.x - r > view.x + view.w || L.y + r < view.y || L.y - r > view.y + view.h) continue
        const rr = Math.max(2, Math.round(r / scale / 2) * 2) // 半径按 2 个光照像素分档，缓存命中率高
        const s = lightSprite('#ffffff', rr)
        lctx.globalAlpha = L.strength ?? 0.88 // 不完全挖空，光圈中心保留一点夜色，不会像白天
        lctx.drawImage(s, Math.round((L.x - ox) / scale) - rr - 1, Math.round((L.y - oy) / scale) - rr - 1)
        visible.push(L, rr)
      }
      ctx.save()
      ctx.imageSmoothingEnabled = false
      ctx.globalAlpha = dark
      ctx.drawImage(lightmap, 0, 0, lw, lh, ox, oy, lw * scale, lh * scale)
      // 暖色光晕（screen 混合：只提亮不过曝，冷色地面上也保持暖调）。低画质省掉这一层。
      if (level === 'high') {
        ctx.globalCompositeOperation = 'screen'
        ctx.globalAlpha = Math.min(0.4, dark * 0.55)
        for (let i = 0; i < visible.length; i += 2) {
          const L = visible[i], rr = visible[i + 1]
          const gr = Math.max(2, Math.round(rr * 0.75))
          const s = lightSprite(L.color || '#ffb947', gr)
          const d = (gr * 2 + 2) * scale
          ctx.drawImage(s, Math.round(L.x - d / 2), Math.round(L.y - d / 2), d, d)
        }
      }
      ctx.restore()
    },

    // 雨：intensity 0..1。雨滴是独立的定长池，落地时在粒子池里生成水花。
    rain(ctx, view, dt, intensity = 1) {
      const target = Math.round(RN * Math.max(0, Math.min(1, intensity)) * (level === 'low' ? 0.4 : 1))
      rainAmount = target
      if (!target) return
      dt = Math.min(0.05, Math.max(0, dt || 0))
      if (!rainSeeded) {
        for (let i = 0; i < RN; i++) {
          rx[i] = random(); ry[i] = random() * 1.2 - 0.2; rv[i] = 0.85 + random() * 0.3; rEnd[i] = 0.35 + random() * 0.65
        }
        rainSeeded = true
      }
      // 雨滴位置用"相对视口的比例"存储，镜头移动不会把雨一起拖走太多，也不需要回收。
      const fall = dt * 1.6, drift = dt * 0.18
      const splash = level === 'high'
      ctx.save()
      ctx.fillStyle = intensity > 0.7 ? '#cfe9ffaa' : '#d7f2ff88'
      ctx.beginPath()
      for (let i = 0; i < target; i++) {
        ry[i] += fall * rv[i]
        rx[i] -= drift * rv[i]
        if (ry[i] > rEnd[i]) {
          const x = view.x + rx[i] * view.w, y = view.y + rEnd[i] * view.h
          if (splash && random() < 0.6) {
            spawn(SPLASH, x, y, -12 + random() * 24, -30 - random() * 25, 0.22, 1)
            spawn(SPLASH, x, y, -12 + random() * 24, -25 - random() * 20, 0.2, 1)
          }
          rx[i] = random() * 1.1; ry[i] = -0.1 - random() * 0.2; rEnd[i] = 0.35 + random() * 0.65
        }
        if (rx[i] < 0) rx[i] += 1.1
        const x = Math.round(view.x + rx[i] * view.w), y = Math.round(view.y + ry[i] * view.h)
        // 像素斜线：两段 1px 宽的短竖条错开 1px
        ctx.rect(x, y, 1, 3)
        ctx.rect(x - 1, y + 3, 1, 3)
      }
      ctx.fill()
      ctx.restore()
    },

    // 脚步扬尘：在 (x,y) 脚下冒几团小土。
    dust(x, y, { dir = 0, strength = 1 } = {}) {
      const n = level === 'low' ? 2 : 4
      for (let k = 0; k < n; k++) {
        const a = Math.PI + (random() - 0.5) * 1.6 + dir
        spawn(DUST, x + (random() - 0.5) * 6, y - 1, Math.cos(a) * 14 * strength, -6 - random() * 8, 0.35 + random() * 0.2, 1 + random() * 1.5)
      }
    },

    // 落叶：摇树、穿过草丛时调用一次，爆出 n 片叶子。
    leaves(x, y, n = 6) {
      n = level === 'low' ? Math.min(3, n) : n
      for (let k = 0; k < n; k++)
        spawn(LEAF, x + (random() - 0.5) * 24, y - random() * 20, (random() - 0.5) * 18, 4 + random() * 10, 1.2 + random() * 0.8, 2, (random() * LEAF_COLORS.length) | 0)
    },
    // 环境落叶：每帧调用，rate = 每秒片数（只在高画质下生效）。
    ambientLeaves(view, dt, rate = 1.5) {
      if (level !== 'high' || random() > rate * Math.min(0.05, dt || 0)) return
      spawn(LEAF, view.x + random() * view.w, view.y - 4, 6 + random() * 8, 10 + random() * 8, 4 + random() * 2, 2, (random() * LEAF_COLORS.length) | 0)
    },
    // 小火星/光点（投球命中、收服成功等）。
    sparks(x, y, n = 8) {
      n = level === 'low' ? n >> 1 : n
      for (let k = 0; k < n; k++) {
        const a = (k / n) * TAU
        spawn(SPARK, x, y, Math.cos(a) * 40, Math.sin(a) * 40 - 10, 0.45, 1)
      }
    },

    // 草摆动：返回某个世界位置的草尖水平偏移（整数像素）。风从左往右推，相位按位置错开。
    sway(t, x, y, strength = 1) {
      if (level === 'low') return 0
      return Math.round((Math.sin(t * 1.7 + x * 0.045 + y * 0.02) + Math.sin(t * 0.6 + x * 0.013) * 0.5) * strength)
    },
    // 画一小撮会摆动的草（3 根 1px 草叶），用于近景草丛。
    grass(ctx, x, y, t, color = '#3f7a3c', strength = 1.5) {
      const off = api.sway(t, x, y, strength)
      ctx.fillStyle = color
      const bx0 = Math.round(x), by = Math.round(y)
      for (let k = -1; k <= 1; k++) {
        const bx = bx0 + k * 3, h = 7 - Math.abs(k) * 2
        ctx.fillRect(bx, by - h + 2, 1, h - 2) // 草茎不动
        ctx.fillRect(bx + off, by - h, 1, 2) // 草尖随风偏移
      }
    },

    // 精灵弹跳：walking 时一蹦一跳（落地压扁），站着时轻微呼吸。
    // 返回 {dx, dy, sx, sy}：dy 为整数像素的抬高（负数向上），sx/sy 为横纵缩放。
    // 用法：sprite(id, u + b.dx, v + b.dy, face, anim, scale)；需要压扁时 ctx.translate(u,v); ctx.scale(b.sx,b.sy)。
    bob(t, id, walking) {
      const p = phaseOf(id)
      if (walking) {
        const k = (t * 3.4 + p) % 1 // 每秒约 3.4 跳
        const hop = Math.sin(k * Math.PI)
        const land = k < 0.12 ? 1 - k / 0.12 : 0
        return { dx: 0, dy: -Math.round(hop * 2.5), sx: 1 + land * 0.1, sy: 1 - land * 0.1 }
      }
      const b = Math.sin((t * 1.6 + p) * TAU) // 呼吸
      return { dx: 0, dy: 0, sx: 1 - b * (level === 'low' ? 0 : 0.025), sy: 1 + b * (level === 'low' ? 0 : 0.035) }
    },

    // 推进粒子：重力、阻力、寿命。dt 单位秒。
    update(dt) {
      dt = Math.min(0.05, Math.max(0, dt || 0))
      for (let i = alive - 1; i >= 0; i--) {
        life[i] += dt
        if (life[i] >= span[i]) { kill(i); continue }
        const k = kind[i]
        if (k === DUST) { vx[i] *= 1 - dt * 4; vy[i] *= 1 - dt * 3 }
        else if (k === SPLASH) vy[i] += 260 * dt
        else if (k === LEAF) { vx[i] = Math.sin((life[i] + i) * 3) * 14 + vx[i] * 0.2; vy[i] = Math.min(vy[i] + 10 * dt, 18) }
        else if (k === SPARK) { vx[i] *= 1 - dt * 5; vy[i] = vy[i] * (1 - dt * 5) + 30 * dt }
        px[i] += vx[i] * dt
        py[i] += vy[i] * dt
      }
    },

    // 之后生出的粒子记在区域 z 上（见 draw 的 only）。
    tag(z) { mark = z },
    // 画粒子。camera = {x,y,w,h}（世界坐标），视口外的粒子跳过。按种类分批，减少状态切换。
    // only：只画记在这片区域上的粒子（多镜头）；不给就全画。
    draw(ctx, camera, only) {
      if (!alive) return
      const x0 = camera ? camera.x - 8 : -1e9, y0 = camera ? camera.y - 8 : -1e9
      const x1 = camera ? camera.x + camera.w + 8 : 1e9, y1 = camera ? camera.y + camera.h + 8 : 1e9
      ctx.save()
      for (let k = 0; k <= SPARK; k++) {
        if (k === DUST) ctx.fillStyle = DUST_COLOR
        else if (k === SPLASH) ctx.fillStyle = SPLASH_COLOR
        else if (k === SPARK) ctx.fillStyle = SPARK_COLOR
        for (let i = 0; i < alive; i++) {
          if (kind[i] !== k || (only != null && zone[i] !== only)) continue
          const x = px[i], y = py[i]
          if (x < x0 || x > x1 || y < y0 || y > y1) continue
          const f = life[i] / span[i]
          if (k === DUST) {
            // 土团先长大后变淡；透明度分 4 档，保持像素块的干净边缘。
            ctx.globalAlpha = Math.ceil((1 - f) * 4) / 5
            const s = Math.round(size[i] + f * 3)
            ctx.fillRect(Math.round(x - s / 2), Math.round(y - s / 2), s, s)
          } else if (k === SPLASH) {
            ctx.globalAlpha = 1 - f * 0.6
            ctx.fillRect(Math.round(x), Math.round(y), 1, 1)
          } else if (k === LEAF) {
            ctx.globalAlpha = f > 0.8 ? (1 - f) * 5 : 1
            ctx.fillStyle = LEAF_COLORS[tint[i]]
            // 叶子翻转：宽 2 高 1 和宽 1 高 2 交替
            if (((life[i] * 6 + i) | 0) & 1) ctx.fillRect(Math.round(x), Math.round(y), 2, 1)
            else ctx.fillRect(Math.round(x), Math.round(y), 1, 2)
          } else {
            ctx.globalAlpha = 1 - f
            ctx.fillRect(Math.round(x) - 1, Math.round(y), 3, 1)
            ctx.fillRect(Math.round(x), Math.round(y) - 1, 1, 3)
          }
        }
      }
      ctx.restore()
    },

    // 调试/验证用
    stats() {
      return { particles: alive, capacity: level === 'low' ? N >> 1 : N, drops: rainAmount, quality: level, auto, frameAvgMs: +avg.toFixed(2), lightSprites: sprites.size }
    },
    clear() { alive = 0; rainSeeded = false },
  }
  return api
}
