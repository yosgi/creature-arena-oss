// Two independent seats, one via loopback and one via the actual LAN address.
const { chromium } = require('playwright-core')
const jsQR = require('jsqr')
const assert = require('node:assert/strict')
const dir = require('node:path').join(__dirname, '../../build/prologue-check')
require('node:fs').mkdirSync(dir, { recursive: true })
const local = process.argv[2] || 'http://127.0.0.1:8870'
const regular = process.argv[3]

async function readQR(locator) {
  const { pixels, size } = await locator.evaluate(async (img) => {
    await img.decode()
    const size = img.clientWidth
    const c = document.createElement('canvas')
    c.width = c.height = size
    const g = c.getContext('2d')
    g.imageSmoothingEnabled = false
    g.drawImage(img, 0, 0, size, size)
    return { pixels: Array.from(g.getImageData(0, 0, size, size).data), size }
  })
  return jsQR(new Uint8ClampedArray(pixels), size, size)?.data
}

;(async () => {
  const browser = await chromium.launch({ channel: 'chrome' })
  try {
    const host = await browser.newPage({ locale: 'zh-CN', viewport: { width: 1024, height: 680 } })
    const peer = await browser.newPage({ locale: 'zh-CN',
      viewport: { width: 390, height: 844 },
      isMobile: true,
      hasTouch: true,
    })
    const both = (fn) => Promise.all([host, peer].map(fn))
    const shot = (name) => host.screenshot({ path: dir + '/lan-' + name + '.png', animations: 'disabled' })
    const errors = []
    await both((p) => p.on('pageerror', (e) => errors.push(e.message)))
    const { lanOrigin } = await (await host.request.get(local + '/info')).json()
    assert.ok(lanOrigin && !lanOrigin.includes('127.0.0.1'))
    if (regular) {
      assert.equal((await (await host.request.get(regular + '/info')).json()).lanOrigin, undefined)
      await host.goto(regular)
      await host.click('#modeFriends')
      await host.click('#lan')
      if (await host.isVisible('summary')) await host.click('summary')
      await shot('entry')
      await host.click('#lanHost')
      await host.waitForURL(local + '/')
    } else await host.goto(local)
    await host.click('#modeFriends')
    await host.waitForSelector('#lan.local')
    await host.click('#explore')
    const code = await host.innerText('#roomcode')
    const invite = lanOrigin + '/#' + code
    await host.fill('#name', '小林')
    await host.click('#look3')
    for (const [width, height] of [
      [1024, 680],
      [390, 844],
      [320, 568],
      [667, 375],
    ]) {
      await host.setViewportSize({ width, height })
      const mini = await host.isVisible('#showqr')
      if (mini) await host.click('#showqr')
      const img = host.locator('.lan-invite img:visible')
      await img.waitFor()
      const link = await readQR(img)
      await shot('invite' + width)
      assert.equal(link, invite)
      const box = await img.boundingBox()
      assert.ok(box.y >= 0 && box.y + box.height <= height)
      if (mini) await host.click('#lanClose')
    }
    await host.setViewportSize({ width: 1024, height: 680 })
    await host.context().grantPermissions(['clipboard-read', 'clipboard-write'], { origin: local })
    // Intercept the write so tests never change the player's actual clipboard.
    await host.evaluate(() => {
      navigator.clipboard.writeText = async (text) => {
        window.copied = text
      }
    })
    await host.click('#copy')
    assert.equal(await host.evaluate(() => window.copied), invite)
    const link = await readQR(host.locator('.lan-invite img:visible'))
    await peer.goto(link)
    assert.equal(await peer.innerText('#roomcode'), code)
    await host.waitForSelector('#solo', { state: 'detached' })
    assert.equal(await host.inputValue('#name'), '小林')
    assert.equal(await host.getAttribute('#look3', 'aria-pressed'), 'true')
    await peer.fill('#name', '小月')
    await both((p) => p.click('#ready'))
    await both((p) => p.waitForSelector('#pick0'))
    await peer.reload()
    await peer.waitForSelector('#pick0')
    await both((p) => p.waitForSelector('#pause', { state: 'hidden' }))
    await both((p) => p.click('#pick0'))
    await both((p) => p.click('#ok'))
    await both((p) => p.waitForSelector('#atlas:not(:disabled)'))
    await both((p) => p.click('#atlas'))
    await both((p) => p.locator('#exits button').filter({hasText:'海风研究所'}).click())
    await both((p) => p.waitForSelector('#ui.indoors #atlas:not(:disabled)'))
    await host.reload()
    await host.waitForSelector('#ui.indoors #atlas:not(:disabled)')
    await both((p) => p.waitForSelector('#pause', { state: 'hidden' }))
    // Join by address and code in a separate room.
    await host.goto(local + '/')
    await host.reload()
    await host.click('#newTrip') // there is an adventure to go on with now
    await host.click('#modeFriends')
    await host.click('#explore')
    const second = await host.innerText('#roomcode')
    if (regular) {
      await peer.goto(regular)
      await peer.tap('#modeFriends')
      await peer.tap('#lan')
      if (await peer.isVisible('summary')) await peer.tap('summary')
      await peer.fill('#lanAddress', 'https://example.org/')
      await peer.tap('#lanJoin')
      assert.match(await peer.innerText('#lanHelp'), /请填写/)
      await peer.fill('#lanAddress', new URL(lanOrigin).host)
      await peer.tap('#lanJoin')
      await peer.waitForURL(lanOrigin + '/')
    } else {
      await peer.goto(lanOrigin + '/')
      await peer.reload()
    }
    if (!regular) await peer.tap('#newTrip')
    await peer.tap('#modeFriends')
    await peer.fill('#invite', second)
    await peer.tap('#join')
    assert.equal(await peer.innerText('#roomcode'), second)
    assert.deepEqual(errors, [])
    console.log(
      'LAN PASS: decoded QR in 4 sizes, copied LAN invite, joined by QR and code, reconnected both seats, walked to lab',
    )
  } finally {
    await browser.close()
  }
})().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
