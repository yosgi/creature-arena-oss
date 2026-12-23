// Same URL and seats throughout. Exercise actual RTC packets, including a
// lost confirmation, and a browser without WebRTC.
const { chromium } = require('playwright-core')
const assert = require('node:assert/strict')
const path = require('node:path')
const out = path.join(__dirname, '../../build/prologue-check')
require('node:fs').mkdirSync(out, { recursive: true })
const url = process.argv[2] || 'http://127.0.0.1:8867'

;(async () => {
  const browser = await chromium.launch({ channel: 'chrome' })
  try {
    const a = await browser.newPage({ locale: 'zh-CN', viewport: { width: 1024, height: 680 } })
    const b = await browser.newPage({ locale: 'zh-CN', viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
    const both = (fn) => Promise.all([a, b].map(fn))
    const errors = []
    await both(async (p) => {
      p.on('pageerror', (e) => errors.push(e.message))
      await p.addInitScript(() => {
        const create = RTCPeerConnection.prototype.createDataChannel
        window.actions = []
        window.viaWS = []
        const write = WebSocket.prototype.send
        WebSocket.prototype.send = function (data) {
          const cmd = JSON.parse(data)
          if (cmd.action) window.viaWS.push(cmd.action)
          return write.call(this, data)
        }
        RTCPeerConnection.prototype.createDataChannel = function (...args) {
          const dc = (window.pipe = create.apply(this, args))
          const send = dc.send.bind(dc)
          dc.send = (raw) => {
            const cmd = JSON.parse(raw)
            if (cmd.action) window.actions.push(cmd.action)
            if (cmd.action && window.dropNext) {
              window.dropNext = false
              dc.close()
              return
            }
            if (!window.blackhole) send(raw)
          }
          return dc
        }
      })
      await p.goto(url)
      await p.click('#modeFriends')
      await p.waitForSelector('#explore')
      assert.equal(await p.innerText('#lan'), '局域网优先')
    })
    await a.click('#explore')
    const code = await a.innerText('#roomcode')
    await a.fill('#name', '小林')
    await b.fill('#invite', code)
    await b.tap('#join')
    await b.fill('#name', '小月')
    await both(async (p) => {
      assert.equal(p.url(), new URL('/#' + code, url).href)
      await p.waitForFunction(() => document.querySelector('#route')?.innerText.includes('双方'), null, { timeout: 13000 })
    })
    await a.screenshot({ path: out + '/same-desktop.png' })
    await b.screenshot({ path: out + '/same-phone.png' })
    await a.click('#ready')
    await b.waitForFunction(() => document.querySelector('#friend')?.innerText.includes('小林'))
    assert.deepEqual(await a.evaluate(() => [actions, viaWS]), [['ok'], []])
    // Close the channel before the next ready command can reach the server.
    await b.evaluate(() => { window.dropNext = true })
    await b.tap('#ready')
    await both(p => p.waitForSelector('#pick0'))
    assert.deepEqual(await b.evaluate(() => [actions, viaWS]), [['ok'], ['ok']])
    await both(p => p.click('#pick0'))
    await both(p => p.click('#ok'))
    await both(p => p.waitForSelector('#atlas:not(:disabled)'))
    await a.keyboard.down('ArrowRight')
    await a.waitForTimeout(300)
    await a.keyboard.up('ArrowRight')
    assert.ok(await a.evaluate(() => actions.includes('axis') && !viaWS.includes('axis')))
    // Simulate a silent Wi-Fi loss. The watchdog replays the lab visit.
    await a.evaluate(() => { window.blackhole = true })
    await both(p => p.click('#atlas'))
    await both(p => p.locator('#exits button').filter({hasText:'海风研究所'}).click())
    await a.waitForFunction(() => window.viaWS.includes('interact'), null, { timeout: 8000 })
    await both(p => p.waitForSelector('#ui.indoors #atlas:not(:disabled)', { timeout: 16000 }))
    await both(async (p) => {
      assert.equal(p.url(), new URL('/#' + code, url).href)
      await p.reload()
      await p.waitForSelector('#ui.indoors #atlas:not(:disabled)')
      await p.waitForFunction(() => window.pipe?.readyState === 'open', null, { timeout: 13000 })
    })
    const c = await browser.newPage({ locale: 'zh-CN', viewport: { width: 320, height: 568 } })
    await c.addInitScript(() => { window.RTCPeerConnection = undefined })
    await c.goto(url)
    await c.click('#modeFriends')
    await c.click('#explore')
    await c.waitForSelector('#route[data-route="online"]')
    await c.click('#solo')
    await c.waitForSelector('#pick0')
    assert.deepEqual(errors, [])
    console.log('PASS same URL, code, RTC input, lost ready, mixed routes, silent loss, walking, reconnect and no WebRTC')
  } finally {
    await browser.close()
  }
})().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
