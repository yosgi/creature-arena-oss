// Screenshots and frame times of the outdoor terrain, for development. Not part of the smoke
// tests.
// Usage: NODE_PATH=build/prologue-check/node_modules node adventure/tools/terrain_shots.cjs http://127.0.0.1:8906/ <label> [--zones=9,10] [--perf] [--phone]
// Enters the field alone and changes the snapshots received by game.js, so that the player
// stands on a cell of zone z. The server is not affected.
// The camera is chosen for each map: the free cell whose 15x10 window has the most kinds of
// terrain and shoreline.
const { chromium } = require('playwright-core')
const path = require('node:path')
const fs = require('node:fs')
const url = process.argv[2] || 'http://127.0.0.1:8906/'
const tag = process.argv[3] || 'now'
const arg = k => (process.argv.find(a => a.startsWith('--' + k + '=')) || '').split('=')[1]
const out = path.join(__dirname, '../../build/prologue-check/terrain')
fs.mkdirSync(out, { recursive: true })

function spot(rows) {
  const H = rows.length, W = rows[0].length
  let best = null
  for (let y = 7; y < H - 7; y += 2) for (let x = 9; x < W - 9; x += 2) {
    if (!'.=,'.includes(rows[y][x])) continue
    const kinds = new Set()
    let edge = 0
    for (let j = y - 5; j <= y + 5; j++) for (let i = x - 8; i <= x + 8; i++) {
      const k = rows[j][i]
      kinds.add(k)
      if (k === '~' && rows[j][i + 1] !== '~') edge++
      if (k === '=' && rows[j + 1]?.[i] !== '=') edge += .3
    }
    const score = kinds.size * 10 + Math.min(edge, 30) - Math.hypot(x - 32, y - 26) * .15
    if (!best || score > best[0]) best = [score, x, y]
  }
  return [best[1] * 24 + 12, best[2] * 24 + 12]
}

async function main() {
  const info = await (await fetch(url + 'info.json')).json()
  const n = info.field.zones.length
  const zones = arg('zones') ? arg('zones').split(',').map(Number) : [...Array(n).keys()]
  const phone = process.argv.includes('--phone')
  const perf = process.argv.includes('--perf')
  const browser = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-swiftshader', '--disable-background-timer-throttling'] })
  const p = await browser.newPage(phone ? { viewport: { width: 375, height: 812 }, isMobile: true, hasTouch: true } : { viewport: { width: 1060, height: 670 } })
  p.setDefaultTimeout(9000)
  await p.addInitScript(() => { for (const k of ['keyboard', 'touch', 'pad']) try { localStorage.setItem('summer.tutorial.story.' + k, '1') } catch {} })
  p.on('pageerror', e => console.log('PAGEERROR', e.message))
  await p.route('**/game.js', async route => {
    const r = await route.fetch()
    // Fail when the draw call is not found instead of measuring nothing without notice.
    const text = await r.text(), call = /(\w+)\.draw\(ctx, s, me, W, H, t\)/
    if (!call.test(text)) throw Error('terrain_shots: no world draw call in art.js')
    const body = text.replace(call, "{ const t0=performance.now(); $1.draw(ctx, s, me, W, H, t); (window.__draws||(window.__draws=[])).push(performance.now()-t0) }")
    await route.fulfill({ response: r, body })
  })
  // Time of world.draw in milliseconds, one number for each frame.
  await p.route('**/art.js', async route => {
    const r = await route.fetch()
    const body = (await r.text()).replace("else if (s.scene.kind === 'field') field.draw(ctx, s, me, W, H, t)",
      "else if (s.scene.kind === 'field') { const t0=performance.now(); field.draw(ctx, s, me, W, H, t); (window.__draws||(window.__draws=[])).push(performance.now()-t0) }")
    await route.fulfill({ response: r, body })
  })
  await p.goto(url)
  await p.waitForSelector('#modeSolo')
  await p.locator('#modeSolo').click()
  await p.locator('#solo').click()
  await p.locator('#pick1').click()
  await p.locator('#ok').click()
  await p.waitForSelector('#atlas')
  await p.waitForTimeout(800)
  const cdp = perf ? await p.context().newCDPSession(p) : null
  const results = []
  for (const z of zones) {
    const region = await (await fetch(url + 'region-' + z + '.json')).json()
    const at = arg('at') ? arg('at').split(',').map(Number) : spot(region.rows)
    // Stutter on entering a zone: record frames from before the change (CPU slowed down 4 times)
    // and report the longest frame within 1.5 seconds, the number of frames above 50 ms, and the
    // longest field.draw.
    if (perf) {
      await cdp.send('Emulation.setCPUThrottlingRate', { rate: 4 })
      await p.evaluate(() => { window.__entry = []; window.__draws = []; let last = performance.now(), end = last + 1500
        const tick = now => { window.__entry.push(now - last); last = now; if (now < end) requestAnimationFrame(tick) }; requestAnimationFrame(tick) })
    }
    await p.evaluate(([z, at]) => {
      window.__force = d => {
        if (d.scene.kind !== 'field') return d
        d.players.forEach((q, i) => { q.region = z; q.pos = i ? [at[0] + 40, at[1] + 10] : at; q.moving = false })
        d.scene.wild = []
        d.scene.people = []
        d.scene.minutes = 600
        if (d.scene.trip) { d.scene.trip.sky = '晴'; d.scene.trip.spots = [] }
        d.scene.goal = null
        return d
      }
    }, [z, at])
    await p.waitForTimeout(1600)
    const name = tag + '-' + (phone ? 'phone-' : '') + String(z).padStart(2, '0') + '-' + info.field.zones[z]
    await p.screenshot({ path: path.join(out, name + '.png') })
    if (perf) {
      const entry = await p.evaluate(() => { const e = window.__entry.slice(2); return { max: +Math.max(...e).toFixed(1), over50: e.filter(v => v > 50).length, drawMax: +Math.max(...window.__draws).toFixed(1) } })
      await cdp.send('Emulation.setCPUThrottlingRate', { rate: 1 })
      const row = { z, entryX4: entry }
      for (const rate of [1, 4]) {
        await cdp.send('Emulation.setCPUThrottlingRate', { rate })
        await p.waitForTimeout(400)
        await p.evaluate(() => { window.__draws = []; window.__frames = []; let last = performance.now()
          const tick = now => { window.__frames.push(now - last); last = now; if (window.__frames.length < 400) requestAnimationFrame(tick) }; requestAnimationFrame(tick) })
        // Moves the camera left and right, which covers new blocks and animated layers.
        for (let k = 0; k < 12; k++) {
          await p.evaluate(([z, at, k]) => {
            const old = window.__force
            window.__force = d => { d = old(d); if (d.scene.kind === 'field') d.players[0].pos = [at[0] + Math.sin(k) * 420, at[1] + Math.cos(k * .7) * 260]; return d }
          }, [z, at, k])
          await p.waitForTimeout(250)
        }
        const m = await p.evaluate(() => {
          const s = a => { const b = [...a].sort((x, y) => x - y); return { mean: +(b.reduce((x, y) => x + y, 0) / b.length).toFixed(2), p95: +b[Math.floor(b.length * .95)].toFixed(2), max: +b[b.length - 1].toFixed(1), n: b.length } }
          return { draw: s(window.__draws.slice(5)), frame: s(window.__frames.slice(5)), heap: performance.memory ? Math.round(performance.memory.usedJSHeapSize / 1e6) : null }
        })
        row['x' + rate] = m
      }
      await cdp.send('Emulation.setCPUThrottlingRate', { rate: 1 })
      results.push(row)
      console.log(JSON.stringify(row))
    }
    console.log('shot', name)
  }
  if (perf) fs.writeFileSync(path.join(out, tag + '-perf.json'), JSON.stringify(results, null, 1))
  await browser.close()
}
main().catch(e => { console.error(e); process.exit(1) })
