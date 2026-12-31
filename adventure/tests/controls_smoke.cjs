const { chromium } = require('playwright-core')
const assert = require('node:assert/strict')
const dir = require('node:path').join(__dirname, '../../build/prologue-check')
const url = process.argv[2] || 'http://127.0.0.1:8867'
;(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-swiftshader'] })
  try {
    const p = await browser.newPage({ locale: 'zh-CN',
      viewport: { width: 320, height: 568 },
      isMobile: true,
      hasTouch: true,
    })
    const shot = (name) => p.screenshot({ path: dir + '/control-' + name + '.png', animations: 'disabled' })
    const step = (k) => p.waitForSelector('#ui[data-kind="' + k + '"]')
    const state = []
    // This test reads snapshots from the socket. The direct channel has
    // separate coverage in direct_smoke.
    await p.addInitScript(() => { window.RTCPeerConnection = undefined })
    p.on('websocket', (ws) =>
      ws.on('framereceived', (f) => {
        const packet = JSON.parse(f.payload)
        if (packet.scene) state.push(packet)
      }),
    )
    p.on('pageerror', (err) => {
      console.error(err)
      process.exitCode = 1
    })
    const legacy = new URL(url)
    legacy.searchParams.set('chapter','1')
    legacy.searchParams.set('lang','zh')
    await p.goto(legacy.href)
    await p.waitForSelector('#modeSolo')
    assert.equal(new URL(p.url()).search,'?lang=zh')
    assert.equal(await p.locator('#create').count(),0)
    assert.doesNotMatch(await p.innerText('.home'), /剧情冒险|第一章|第二章/)
    await shot('home')
    await p.tap('#collected', { trial: true })
    await p.setViewportSize({ width: 667, height: 375 })
    await shot('home-wide')
    await p.tap('#modeSolo', { trial: true })
    await p.setViewportSize({ width: 320, height: 568 })
    await p.tap('#modeSolo')
    await p.waitForSelector('#solo')
    // Each slot has its own look. Verify that the full figure fits even at the
    // highest point of a step, and that the two story portraits are distinct.
    const counts = await p.evaluate(async () => {
      const { portrait, previewTrainer } = await import('./art.js')
      const canvas = document.createElement('canvas')
      canvas.width = canvas.height = 56
      const g = canvas.getContext('2d')
      const looks = new Set(),
        faces = new Set()
      for (let i = 0; i < 8; i++) {
        const walk = new Set()
        for (const step of [null, 0, 1, 2, 3, 4, 5]) {
          previewTrainer(canvas, i, step)
          const pixels = g.getImageData(0, 0, 56, 56).data
          let visible = false
          for (let j = 3; j < pixels.length; j += 4) {
            if (!pixels[j]) continue
            visible = true
            const y = Math.floor(j / 224),
              x = Math.floor(j / 4) % 56
            if (!x || x === 55 || !y || y === 55) throw Error('Cropped trainer ' + i)
          }
          if (!visible) throw Error('Missing trainer ' + i)
          ;(step === null ? looks : walk).add(canvas.toDataURL())
        }
        if (walk.size < 4) throw Error('Missing walk cycle ' + i)
      }
      canvas.width = canvas.height = 48
      for (let i = 0; i < 10; i++) {
        portrait(canvas, i)
        faces.add(canvas.toDataURL())
      }
      return [looks.size, faces.size]
    })
    assert.deepEqual(counts, [8, 10])
    await p.tap('#look7')
    assert.equal(await p.getAttribute('#look7', 'aria-pressed'), 'true')
    await p.tap('#look0')
    await p.waitForTimeout(750)
    await shot('lobby')
    await p.tap('#solo')
    await step('pick')
    for (const [width, height] of [
      [320, 568],
      [667, 375],
      [390, 844],
    ]) {
      await p.setViewportSize({ width, height })
      await p.waitForTimeout(340)
      const grid = await p.locator('#grid').boundingBox()
      const ok = await p.locator('#ok').boundingBox()
      assert.ok(grid.height > 62 && ok.y + ok.height <= height && ok.y >= grid.y + grid.height)
      await p.tap('#pick17')
      assert.equal(await p.isVisible('#detail'), false)
      assert.equal(await p.locator('.picker-top small').count(), 0)
      await shot('pick' + width)
      await p.tap('#pick3')
      assert.equal(await p.locator('.picks .selected').count(), 1)
      assert.equal(await p.locator('.picks .selected').getAttribute('id'), 'pick3')
    }
    await p.tap('#ok')
    await step('field')
    assert.equal(state.at(-1).scene.kind, 'field')
    assert.deepEqual(state.at(-1).players[0].owned,[3])
    await shot('town')
    const latest = () => state.at(-1).players[0].pos
    const [x, y] = latest()
    const friend = state.at(-1).players[1].pos
    await p.waitForTimeout(400)
    assert.deepEqual(state.at(-1).players[1].pos, friend)
    await p.keyboard.down('a')
    try {
      await require('node:timers/promises').setTimeout(400)
      for (let attempts = 0; latest()[0] >= x - 10 && attempts < 12; attempts++) {
        await require('node:timers/promises').setTimeout(50)
      }
    } finally {
      await p.keyboard.up('a')
    }
    await p.waitForTimeout(250)
    const [x2, y2] = latest()
    assert.ok(x2 < x - 10 && y2 === y, 'keyboard position: ' + JSON.stringify([[x, y], [x2, y2]]))
    await p.waitForTimeout(400)
    assert.deepEqual(latest(), [x2, y2])
    const stick = await p.locator('#stick').boundingBox()
    await p.mouse.move(stick.x + 53, stick.y + 53)
    await p.mouse.down()
    await p.mouse.move(stick.x + 53, stick.y + 95)
    await p.waitForTimeout(330)
    await p.mouse.up()
    await p.waitForTimeout(240)
    assert.ok(latest()[1] > y + 12)
    await shot('walking')
    await p.tap('#atlas')
    await p.locator('#exits button').filter({hasText:'海风研究所'}).tap()
    await p.waitForFunction(()=>document.querySelector('#ui.indoors #atlas:not(:disabled)'))
    await shot('lab')
    await p.locator('#counter').click()
    await p.waitForSelector('#shop')
    assert.equal(await p.innerText('#conversation h3'), '精灵球补给')
    assert.match(await p.innerText('#shop'), /青羽球/)
    assert.doesNotMatch(await p.innerText('#shop'), /香饵|面包|训练装/)
    await p.locator('#shop [data-buy="0"]').click()
    await p.waitForFunction(() => document.querySelector('#receipt')?.textContent.includes('+1'))
    await p.click('#closeSheet')
    await p.tap('#atlas')
    await p.locator('#exits button').filter({hasText:'潮汐镇'}).tap()
    await p.waitForFunction(() => !document.querySelector('#ui.indoors') && document.querySelector('#atlas:not(:disabled)'))
    await p.tap('#atlas')
    await p.locator('#exits button').filter({hasText:'旧照相馆'}).tap()
    await p.waitForFunction(() => document.querySelector('#ui.indoors #atlas:not(:disabled)'))
    await p.locator('#counter').click()
    await p.waitForSelector('#shop')
    assert.equal(await p.innerText('#conversation h3'), '服饰柜台')
    assert.match(await p.innerText('#shop'), /训练装|雨衣|围裙/)
    assert.doesNotMatch(await p.innerText('#shop'), /精灵球|香饵/)
    await shot('clothes')
    console.log('CONTROL PASS')
  } finally {
    await browser.close()
  }
})().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
