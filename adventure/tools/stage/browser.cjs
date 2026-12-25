// The browser of stage.py: keeps one page open and carries out the commands it gets over HTTP.
// Development only. Arguments: control port, game port, picture folder, options as JSON.
const crypto = require('node:crypto')
const http = require('node:http')
const path = require('node:path')
const fs = require('node:fs')
const { chromium } = require(process.env.STAGE_PLAYWRIGHT || 'playwright-core')
const [, , port, gamePort, folder, raw] = process.argv
const options = JSON.parse(raw || '{}')
const secret = process.env.STAGE_SECRET || ''
delete process.env.STAGE_SECRET
const url = 'http://127.0.0.1:' + gamePort + '/'
const sleep = ms => new Promise(done => setTimeout(done, ms))
const problems = []
let page = null

async function open() {
  const [width, height] = (options.size || '1280x720').split('x').map(Number)
  const browser = await chromium.launch({ executablePath: process.env.STAGE_CHROMIUM || undefined,
    channel: process.env.STAGE_CHROMIUM ? undefined : 'chrome', args: ['--use-angle=' + (process.platform === 'darwin' ? 'metal' : 'swiftshader'), '--enable-gpu', '--ignore-gpu-blocklist', '--mute-audio'] })
  const context = await browser.newContext({ viewport: { width, height }, locale: options.lang || 'zh-CN',
    isMobile: !!options.phone, hasTouch: !!options.phone })
  if (!options.fresh) await context.addInitScript(([code, keys, solo]) => {
    try {
      for (const p of ['', 'couch2.']) for (const k of ['keyboard', 'touch', 'pad']) localStorage.setItem(p + 'summer.tutorial.story.' + k, '1')
      localStorage.setItem('summer.' + code, keys[0])
      localStorage.setItem('wild.mode.' + code, solo ? 'solo' : 'couch')
      if (!solo) localStorage.setItem('couch2.summer.' + code, keys[1])
    } catch {}
  }, [options.code, options.keys, options.solo])
  page = await context.newPage()
  page.setDefaultTimeout(9000)
  // `map` shows a whole region: it sets the zoom that the field otherwise picks by itself.
  const zoom = 'const fieldZoom = (s, me, w, h) => '
  await change(context, '/art.js', zoom, zoom + 'window.__stageZoom ? window.__stageZoom : ')
  if (!options.battles) {
    // Without the arena a stage opens in seconds and takes far less memory; `run "s.win()"` ends battles.
    await context.route('**/arena/**', route => route.abort())
    // No cover either: it would wait for the arena.
    await change(context, '/warmup.js', 'if (local && !engine.loaded()', 'if (false && !engine.loaded()')
  }
  page.on('pageerror', e => problems.push('page error: ' + (e.stack || e.message)))
  page.on('console', m => { if (m.type() === 'error' && !/ERR_FAILED/.test(m.text())) problems.push('console: ' + m.text()) })
  await enter()
}
// Serve a file of the page with `to` in place of `from`. It is read from the server and not through the
// browser, whose answer was now and then without the text on a busy computer; and again after a moment,
// for a file that is just being saved.
async function change(context, name, from, to) {
  await context.route(u => u.pathname === name, async route => {
    let got = ''
    for (let n = 0; n < 5; n++) {
      if (n) await sleep(200 * n)
      try {
        const answer = await fetch(url.slice(0, -1) + name, { cache: 'no-store' }), text = await answer.text()
        if (text.includes(from)) return await route.fulfill({ contentType: 'application/javascript', body: text.replace(from, () => to) }).catch(() => {})
        got = answer.status + ', ' + text.length + ' characters'
      } catch (e) { got = e.message }
    }
    problems.push(name + ' no longer contains ' + from + ' (' + got + ')')
    await route.continue().catch(() => {})
  })
}
async function enter() {
  await page.goto('about:blank')
  if (options.fresh) {
    await page.goto(options.solo ? url : url + 'couch.html')
    await page.waitForSelector('#warmup', { state: 'detached', timeout: 60000 })
    return sleep(2500)
  }
  await page.goto(options.solo ? url + '#' + options.code : url + 'couch.html?resume=' + options.code)
  await page.waitForFunction(() => [window, ...[...document.querySelectorAll('iframe')].map(f => f.contentWindow)]
    .some(w => w.document?.getElementById('ui')?.dataset.kind === 'field' || w.document?.getElementById('atlas')), null, { timeout: 30000 })
  await page.waitForSelector('#warmup', { state: 'detached', timeout: 60000 })
  await sleep(1500)
}

const KEYS = { up: 'w', down: 's', left: 'a', right: 'd' }
const SECOND = { up: 'ArrowUp', down: 'ArrowDown', left: 'ArrowLeft', right: 'ArrowRight' }
const file = name => path.join(folder, name + '.png')
const shot = name => page.screenshot({ path: file(name) })

// One command as words. Everything a person can do goes through the keyboard or the mouse.
async function step(words) {
  const [cmd, ...rest] = words
  if (cmd === 'walk' || cmd === 'walk2') {
    // walk up 1.2, walk up+left 0.8
    const map = cmd === 'walk' ? KEYS : SECOND
    const keys = rest[0].split('+').map(d => map[d])
    for (const k of keys) await page.keyboard.down(k)
    await sleep(Number(rest[1] || .5) * 1000)
    for (const k of keys) await page.keyboard.up(k)
  } else if (cmd === 'key') {
    // key e [seconds held]
    await page.keyboard.down(rest[0])
    await sleep(Number(rest[1] || .08) * 1000)
    await page.keyboard.up(rest[0])
    await sleep(120)
  } else if (cmd === 'hold') await page.keyboard.down(rest[0])
  else if (cmd === 'release') await page.keyboard.up(rest[0])
  else if (cmd === 'type') await page.keyboard.type(rest.join(' '))
  else if (cmd === 'click') {
    if (/^\d+$/.test(rest[0])) await page.mouse.click(Number(rest[0]), Number(rest[1]))
    else await page.locator(rest.join(' ')).first().click()
  } else if (cmd === 'press') {
    // press SECONDS SELECTOR: a finger (on a phone) or the mouse stays on it that long
    const { x, y, width, height } = await page.locator(rest.slice(1).join(' ')).first().boundingBox()
    const at = [x + width / 2, y + height / 2], ms = Number(rest[0]) * 1000
    if (options.phone) {
      const cdp = await page.context().newCDPSession(page)
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [{ x: at[0], y: at[1] }] })
      await sleep(ms)
      await cdp.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] })
      await cdp.detach()
    } else {
      await page.mouse.move(...at)
      await page.mouse.down()
      await sleep(ms)
      await page.mouse.up()
    }
  } else if (cmd === 'wait') await sleep(Number(rest[0]) * 1000)
  else if (cmd === 'shot') await shot(rest[0])
  else if (cmd === 'film') {
    // film name seconds [pictures]: a passage as name-00, name-01 ... for a sheet
    const count = Number(rest[2] || 9), gap = Number(rest[1]) * 1000 / Math.max(1, count - 1), start = Date.now()
    for (let n = 0; n < count; n++) {
      await sleep(Math.max(0, start + n * gap - Date.now()))
      await shot(rest[0] + '-' + String(n).padStart(2, '0'))
    }
  } else if (cmd === 'text') {
    const all = []
    for (const frame of page.frames()) {
      const text = await frame.evaluate(() => document.body.innerText).catch(() => '')
      if (text.trim()) all.push(text.replace(/\n\s*\n+/g, '\n').trim())
    }
    return all.join('\n--- next frame ---\n')
  } else if (cmd === 'size') {
    const [width, height] = rest[0].split('x').map(Number)
    await page.setViewportSize({ width, height })
    await sleep(300)
  } else if (cmd === 'map') {
    // map name columns rows: the whole region without the interface, one pixel per world pixel
    const size = page.viewportSize(), hide = on => Promise.all(page.frames().map(f => f.evaluate(on => {
      window.__stageZoom = on ? 1 : 0
      document.getElementById('__stage')?.remove()
      if (on) document.head.insertAdjacentHTML('beforeend', '<style id="__stage">#ui, #hud, #atlas, .hud, #sharedTalk, body > :not(canvas):not(iframe) { visibility: hidden !important } #world, body > canvas { visibility: visible !important }</style>')
    }, on)))
    await page.setViewportSize({ width: rest[1] * 24, height: rest[2] * 24 })
    await hide(true)
    await sleep(2500)
    await shot(rest[0])
    await hide(false)
    await page.setViewportSize(size)
    await sleep(300)
  } else if (cmd === 'reload') await enter()
  else if (cmd === 'eval') return JSON.stringify(await page.evaluate(rest.join(' ').replaceAll(',,', ';')))
  else throw Error('unknown command ' + cmd)
  return ''
}

// Commands may run code in the page, so only stage.py, which knows the secret of this stage, is
// answered, and only under the name of this computer.
const same = (a, b) => a.length === b.length && crypto.timingSafeEqual(Buffer.from(a), Buffer.from(b))
const allowed = request => secret && same(Buffer.from(String(request.headers['x-stage'] || '')).toString('hex'), Buffer.from(secret).toString('hex')) &&
  ['127.0.0.1:' + port, 'localhost:' + port].includes(request.headers.host)
const server = http.createServer(async (request, response) => {
  if (request.method !== 'POST' || !allowed(request)) { response.writeHead(403); return response.end() }
  let body = ''
  for await (const part of request) body += part
  const out = []
  let ok = true
  try {
    for (const words of JSON.parse(body)) {
      if (words[0] === 'quit') { response.end('{"ok":true,"out":""}'); process.exit(0) }
      const text = await step(words)
      if (text) out.push(text)
    }
  } catch (e) { ok = false; out.push(String(e.message || e)) }
  while (problems.length) out.push('!! ' + problems.shift())
  response.end(JSON.stringify({ ok, out: out.join('\n') }))
})
// Playwright closes its browser on this signal but leaves the process running.
process.on('SIGTERM', () => process.exit(0))
open().then(() => server.listen(Number(port), '127.0.0.1')).catch(e => { console.error(e); process.exit(1) })
