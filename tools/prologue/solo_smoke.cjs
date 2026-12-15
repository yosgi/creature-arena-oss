const { chromium } = require('playwright-core')
const assert = require('node:assert/strict')
const dir = require('node:path').join(__dirname, '../../build/prologue-check')
require('node:fs').mkdirSync(dir, { recursive: true })
const url = process.argv[2] || 'http://127.0.0.1:8867'
;(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-swiftshader'] })
  try {
    const p = await browser.newPage({
      viewport: { width: 390, height: 844 },
      isMobile: true,
      hasTouch: true,
    })
    const guest = await browser.newPage()
    const shot = (name) => p.screenshot({ animations: 'disabled', path: dir + '/solo-' + name + '.png' })
    const step = () => p.locator('#ui').getAttribute('data-step')
    const waitStep = (n, timeout = 15000) =>
      p.waitForFunction((n) => Number(document.querySelector('#ui').dataset.step) === n, n, { timeout })
    p.on('pageerror', (e) => {
      console.error(e)
      process.exitCode = 1
    })
    let lockedSeen = false, unlockedSeen = false
    p.on('websocket', socket => socket.on('framereceived', ({ payload }) => {
      const msg = JSON.parse(payload)
      if (!msg.frame || msg.scene.kind !== 'duel') return
      const {side, state} = msg.frame
      const unit = state.units[state.active[side]]
      if (!unit) return
      const locked = msg.journal[msg.players[0].team[unit.slot]].gates[unit.evolution_stage - 1]
      if (locked && state.hand.some(c => c.kind === 'evolve')) {
        console.error('Locked evolution card received')
        process.exitCode = 1
      }
      if (locked) lockedSeen = true
      if (unit.evolution_stage === 1 && state.hand.some(c => c.kind === 'evolve')) unlockedSeen = true
    }))
    await p.goto(url, { waitUntil: 'networkidle' })
    await shot('home')
    await p.tap('#create')
    await p.waitForSelector('#solo')
    await shot('lobby')
    await p.tap('#look4')
    await p.tap('#solo')
    await waitStep(1)
    assert.equal(await p.locator('.dialog small').count(), 0)
    assert.ok(await p.isEnabled('#ok'))
    await guest.goto(p.url())
    await guest.getByText('房主已开始单人冒险，请另建房间').waitFor()
    await guest.close()
    await p.reload()
    await waitStep(1)
    console.log('Host resumed. Late join refused.')
    for (let n = 1; n <= 55; n++) {
      await waitStep(n)
      const k = await p.locator('#ui').getAttribute('data-kind')
      console.log(n, k)
      if ([1, 3, 5, 7, 8, 13, 24, 27, 31, 32, 34, 40, 44].includes(n)) {
        await p.waitForTimeout(310)
        await shot('new' + n)
      }
      if (k === 'walk' || k === 'split') {
        if (n === 32) {
          await p.tap('#lead12')
          await p.waitForSelector('#party button:first-child#lead12')
        }
        await p.tap('#go')
        await p.waitForFunction(() => !document.querySelector('#go').innerText.startsWith('前往'))
        await p.tap('#go')
      } else if (k === 'pick') {
        await p.tap('#pick17')
        assert.equal(await p.isVisible('#detail'), false)
        assert.equal(await p.locator('.picker-top small').count(), 0)
        await shot('picked')
        await p.tap('#ok')
      } else if (k === 'recruit') {
        assert.equal(await p.locator('#lineup .empty').count(), 2)
        assert.ok(await p.isEnabled('#ok'))
        await p.tap('#pick12')
        await p.tap('#pick8')
        assert.equal(await p.locator('#lineup .empty').count(), 0)
        await shot('recruited')
        await p.tap('#ok')
      } else if (k === 'vote') {
        await p.tap('#v1')
      } else if (k === 'signal') {
        assert.equal(await p.locator('#ui .hint').count(), 0)
        for (let i = 0; i < 6; i++) {
          await p.waitForFunction(
            (i) => document.querySelector('.badge')?.innerText.includes(i + ' / 6'),
            i,
          )
          const color = await p.innerText('.signal')
          assert.ok('金蓝红'.includes(color[0]))
          await p.tap('#lamp' + '金蓝红'.indexOf(color[0]))
        }
      } else if (k === 'rescue' || k === 'duel') {
        await p.waitForSelector('.engine.active', { timeout: 90000 })
        await p.waitForTimeout(900)
        await shot(k + '-opening')
        await p.waitForTimeout(4500)
        await shot(k)
        for (let seconds = 0; seconds < 490 && (await step()) === String(n); seconds += 4) {
          const box = await p.locator('iframe').boundingBox()
          await p.mouse.move(box.x + box.width * 0.71, box.y + box.height * 0.91)
          await p.mouse.down()
          await p.mouse.move(box.x + box.width * 0.5, box.y + box.height * 0.45, { steps: 8 })
          await p.mouse.up()
          await p.waitForTimeout(4000)
          if ((await p.locator('#ui').getAttribute('data-kind')) === 'retry') {
            await shot('retry')
            assert.doesNotMatch(await p.innerText('#ui'), /进化牌|重击|护盾/)
            await p.tap('#ok')
            await p.waitForSelector('.engine.active', { timeout: 90000 })
          }
        }
      } else if (k === 'end') {
        assert.match(await p.innerText('body'), /小林.*小岚/)
        await shot('end')
        assert.ok(lockedSeen && unlockedSeen, 'Evolution should become available during the duel')
        await p.tap('#ok')
        await p.tap('#journal')
        await p.waitForSelector('.book-list article')
        assert.equal(await p.locator('.book-list article').count(), 3)
        await shot('book')
        await p.tap('#lanClose')
        await p.tap('#create')
        await p.waitForSelector('#solo')
        const book = await p.evaluate(() => JSON.parse(localStorage.getItem('prologue.book')))
        assert.ok(book[17].level >= 2)
        console.log('SOLO PASS')
        return
      } else await p.tap('#ok')
    }
    throw Error('Missing end')
  } finally {
    await browser.close()
  }
})().catch((e) => {
  console.error(e)
  process.exitCode = 1
})
