// 战后成长清单与进化仪式。
// 纯逻辑（经验条分段、每只伙伴的文字、待播进化）不碰 DOM，可以直接用 node 测（tools/prologue/ceremony_test.mjs）。
// 仪式只在本机播放：服务端早已把经验、等级、形态写好，这里不发任何指令，所以不卡服务端，也不冻结联机的同伴。

// 经验条分段。bar = [之前经验, 之前本级起点, 之前升级所需, 之后经验, 之后本级起点, 之后升级所需]（见 journey.growth_row）。
// 没升级：一段，从之前的进度走到之后的进度。升级：两段，先走满，再从 0 走到新等级的进度。升到上限（升级所需为 null）就停在满格。
export function barSegments(bar, levelled) {
  const [x0, f0, n0, x1, f1, n1] = bar
  const part = (x, f, n) => (n == null || n <= f ? 1 : Math.max(0, Math.min(1, (x - f) / (n - f))))
  const from = part(x0, f0, n0), to = part(x1, f1, n1)
  if (!levelled) return [{ from, to }]
  return [{ from, to: 1 }, { from: 0, to }]
}

// 一只伙伴结算时依次出现的几行字。name(key) 把形态键换成显示名。
export function rowLines(row, name) {
  const who = name(row.old)
  const lines = []
  // 放生（row.release）时留在队伍里的每只都直接「获得」经验，不分上场 / 跟队。
  if (row.gained > 0) lines.push(who + (row.fought || row.release ? ' 获得了 ' : ' 跟队获得了 ') + row.gained + ' 点经验')
  else if (row.capped) lines.push(who + ' 已到等级上限，没有获得经验')
  if (row.levelled) lines.push(who + ' 升到了 Lv.' + row.level + '！')
  if (row.evolved) lines.push('咦？' + who + ' 的样子……')
  return lines
}

// 这次结算里还没播过仪式的进化。seen 是播过的结算编号集合（重连、重绘不重播）。
export function pendingEvolutions(result, seen) {
  if (!result?.id || seen.has(result.id)) return []
  return (result.growth || []).filter(r => r.evolved)
}

// 播过仪式的结算编号存在 sessionStorage，刷新页面也不会再播一次。
export function seenStore(storage, key = 'prologue.ceremonies') {
  let ids = []
  try { ids = JSON.parse(storage?.getItem(key) || '[]') } catch { ids = [] }
  const set = new Set(Array.isArray(ids) ? ids : [])
  return {
    has: id => set.has(id),
    add(id) {
      set.add(id)
      try { storage?.setItem(key, JSON.stringify([...set].slice(-40))) } catch { /* 隐私模式写不进去也没关系 */ }
    },
  }
}

// 交替剪影的切换间隔：从慢到快。t 为 0–1 的进度。
export function swapInterval(t) {
  return Math.round(420 - 370 * Math.min(1, Math.max(0, t)) ** 1.6)
}

// ---------- 仪式（DOM） ----------
let current = null

export function active() {
  return !!current
}
// 键盘、手柄的确认键都走这里：动画中按下就直接揭晓，揭晓后按下就关掉。
export function confirm() {
  current?.confirm()
}

// 依次播放每一只的进化。opts: { name, paint(canvas, key), load(keys) → Promise, beep(cue), reduced }
export async function playAll(rows, opts) {
  for (const row of rows) await play(row, opts)
}

export function play(row, { name, paint, load, beep, reduced }) {
  return new Promise(resolve => {
    const oldName = name(row.old), newName = name(row.form)
    const root = document.createElement('div')
    root.id = 'evoCeremony'
    root.className = reduced ? 'gentle' : ''
    root.setAttribute('role', 'dialog')
    root.setAttribute('aria-modal', 'true')
    root.setAttribute('aria-label', '进化')
    root.innerHTML =
      '<div class="evoStage"><div class="evoGlow"></div><div class="evoSprites">' +
      '<canvas class="evoOld" width="48" height="48"></canvas><canvas class="evoNew" width="48" height="48"></canvas></div>' +
      '<div class="evoBurst" aria-hidden="true"></div></div>' +
      '<p class="evoText" aria-live="polite"></p>' +
      '<button class="gold evoOk" hidden>继续</button>'
    document.body.appendChild(root)
    const $ = s => root.querySelector(s)
    const text = $('.evoText'), button = $('.evoOk')
    const oldCanvas = $('.evoOld'), newCanvas = $('.evoNew')
    const timers = []
    let swap = 0, revealed = false, closed = false
    const later = (fn, ms) => timers.push(setTimeout(fn, ms))
    const draw = () => { paint(oldCanvas, row.old); paint(newCanvas, row.form) }
    draw()
    Promise.resolve(load?.([row.old, row.form])).then(draw, () => {})
    text.textContent = '咦？' + oldName + ' 的样子……'
    requestAnimationFrame(() => root.classList.add('open'))
    beep('notice')

    function alternate(start, total) {
      // 旧/新剪影交替出现，越来越快。
      const tick = () => {
        if (revealed || closed) return
        const t = (performance.now() - start) / total
        if (t >= 1) return
        swap ^= 1
        root.classList.toggle('showNew', !!swap)
        timers.push(setTimeout(tick, swapInterval(t)))
      }
      tick()
    }
    function reveal() {
      if (revealed) return
      revealed = true
      for (const id of timers) clearTimeout(id)
      root.classList.remove('pulse', 'morph')
      root.classList.add('showNew', 'reveal')
      if (!reduced) {
        const burst = $('.evoBurst')
        burst.innerHTML = Array.from({ length: 18 }, (_, i) =>
          '<i style="--a:' + (i * 20) + 'deg;--d:' + (70 + (i % 3) * 26) + 'px"></i>').join('')
      }
      beep('evolveFanfare')
      text.textContent = '恭喜！' + oldName + ' 进化成了 ' + newName + '！'
      button.hidden = false
      // 防止连按：揭晓后稍等一下再接受「继续」。
      button.disabled = true
      timers.push(setTimeout(() => { button.disabled = false; button.focus({ preventScroll: true }) }, 450))
    }
    function close() {
      if (closed) return
      closed = true
      for (const id of timers) clearTimeout(id)
      root.classList.remove('open')
      setTimeout(() => root.remove(), reduced ? 0 : 220)
      current = null
      resolve()
    }
    current = {
      confirm() {
        if (!revealed) reveal()
        else if (!button.disabled) close()
      },
    }
    button.onclick = () => { beep('confirm'); close() }

    if (reduced) {
      // 柔和版：不闪白、不交替，只是慢慢淡入新形态。
      later(() => root.classList.add('morph'), 900)
      later(reveal, 2600)
      return
    }
    later(() => { root.classList.add('pulse'); beep('evolveRise') }, 700)
    later(() => { root.classList.add('morph'); alternate(performance.now(), 3200) }, 1500)
    later(() => root.classList.add('flash'), 4700)
    later(reveal, 4900)
  })
}
