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
    let lockedSeen = false, current, evolutionReady = false, retries = 0
    await p.addInitScript(() => {
      // Inspect authoritative frames on the socket. LAN handover has a separate test.
      window.RTCPeerConnection = undefined
      window.tones = []
      const start = OscillatorNode.prototype.start
      OscillatorNode.prototype.start = function (...args) {
        window.tones.push(this.frequency.value)
        return start.apply(this, args)
      }
      if (!localStorage.getItem('prologue.companions'))
        localStorage.setItem('prologue.book', JSON.stringify({17:{level:10,xp:940}}))
    })
    p.on('websocket', socket => socket.on('framereceived', ({ payload }) => {
      const msg = JSON.parse(payload)
      if (msg.scene) current = msg
      if (!msg.frame) return
      const {side, state} = msg.frame
      const unit = state.units[state.active[side]]
      if (!unit) return
      const growth = msg.journal[msg.players[0].team[unit.slot]]
      const locked = growth.level < (unit.evolution_stage === 1 ? 5 : 10) || unit.evolution_stage >= unit.max_evolution_stage
      evolutionReady = state.hand.some(c => c.kind === 'evolve')
      if (locked && evolutionReady) {
        console.error('Locked evolution card received')
        process.exitCode = 1
      }
      if (msg.scene.kind !== 'duel') return
      if (locked) lockedSeen = true
      if (growth.level !== 1 || growth.xp !== 0 || unit.evolution_stage !== 1)
        throw Error('Duel must retain the entry level and form')
    }))
    await p.goto(url, { waitUntil: 'networkidle' })
    await shot('home')
    await p.tap('#journal')
    assert.doesNotMatch(await p.innerText('.book-list'), /Lv\.|EXP/)
    await p.tap('#lanClose')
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
    for (let n = 1; n <= 240; n++) {
      await waitStep(n)
      const k = await p.locator('#ui').getAttribute('data-kind')
      console.log(n, k)
      if ([1, 3, 5, 7, 8].includes(n) || k === 'photo' || current.sheltered || k === 'split') {
        await p.waitForTimeout(310)
        await shot('new' + n)
      }
      if (k === 'postcard' || k === 'ticket' || current.scene.cue === 'exchange' || current.train || current.gone)
        await shot('chapter-' + n)
      if (current.scene.cue === 'alarm') {
        assert.equal(await p.evaluate(() => window.tones.filter(hz => hz === 392).length), 3)
        await shot('alarm')
        await p.tap('#sound')
      }
      if (['walk','split','search'].includes(k)) {
        const target = current.scene.target
        if (['light', 'yard', 'pier'].includes(target)) {
          assert.equal(await p.locator('#party button').count(), 1)
          assert.deepEqual(current.players[0].team, [17])
          if (!current.maple && !current.storm && !current.dusk) assert.equal(current.journal[17].xp, 0)
          if (target === 'pier') assert.equal(current.journal[17].level, 2)
          await p.tap('#lead17')
          await shot('journal-' + n)
          await p.tap('#lanClose')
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
      } else if (['ticket','vote','inspect','homeChoice'].includes(k)) {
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
      } else if (k === 'rails') {
        await shot('tracks')
        for (const i of [0,1,4,5]) {
          const target = [2,1,2,1,0,3,0,3][i]
          for (let j=0;j<3 && current.scene.track[i]!==target;j++) {
            const next=(current.scene.track[i]+1)%4
            await p.tap('#rail'+i)
            await p.waitForSelector('#rail'+i+'[data-angle="'+next+'"]')
          }
        }
        await p.waitForSelector('#ok')
        await p.waitForTimeout(950)
        await shot('connected')
        await p.tap('#ok')
      } else if (['rescue','duel','gym','post','orchardBattle'].includes(k)) {
        retries = 0
        await p.waitForSelector('.engine.active', { timeout: 90000 })
        await p.waitForTimeout(900)
        await shot(k + '-opening')
        await p.waitForTimeout(4500)
        await shot(k)
        if (k === 'duel') {
          await p.waitForTimeout(5500)
          assert.equal(evolutionReady,false)
          await shot('evolution-locked')
        }
        for (let seconds = 0; seconds < 490 && (await step()) === String(n); seconds += 1.25) {
          if (evolutionReady) {
            const box = await p.locator('iframe').boundingBox()
            await p.mouse.move(box.x + box.width * 0.71, box.y + box.height * 0.91)
            await p.mouse.down()
            await p.mouse.move(box.x + box.width * 0.5, box.y + box.height * 0.45, { steps: 8 })
            await p.mouse.up()
          }
          await p.waitForTimeout(1250)
          if ((await p.locator('#ui').getAttribute('data-kind')) === 'retry') {
            assert.ok(++retries <= 5, k + ' retry limit reached')
            console.log(k + ' retry', retries)
            await shot('retry')
            assert.doesNotMatch(await p.innerText('#ui'), /进化牌|重击|护盾/)
            await p.tap('#ok')
            await p.waitForSelector('.engine.active', { timeout: 90000 })
            await p.waitForTimeout(600)
            await shot('retry-' + retries)
          }
        }
      } else if (k === 'result') {
        const {start, level, gained, evolutions} = current.outcome
        const battle = current.scene.battle
        assert.equal(await p.innerText('.level b'), 'Lv.' + level)
        assert.equal(await p.locator('.evolution').count(), evolutions.length)
        if (gained) assert.ok((await p.innerText('.experience')).includes('+' + gained + ' EXP'))
        await shot(battle + '-result')
        if (battle === 'duel') {
          assert.equal(start, 1)
          assert.equal(level,2)
          assert.equal(gained,13)
          assert.equal(evolutions.length,0)
          assert.match(await p.innerText('.experience'), /还差 20 EXP/)
          await p.setViewportSize({width: 667, height: 375})
          await shot('result-wide')
          await p.setViewportSize({width: 390, height: 844})
          await p.reload()
          await waitStep(n)
          assert.deepEqual(current.outcome, {start, level, gained, evolutions})
          await p.tap('#sound')
        } else assert.ok(level > 1 && level <= 10)
        await p.tap('#ok')
      } else if (k === 'tickets') {
        const saved=p.waitForEvent('download')
        await p.tap('#save')
        assert.match((await saved).suggestedFilename(), /枫桥站/)
        await p.tap('#ok')
      } else if (k === 'end') {
        assert.deepEqual(current.decisions,[1,1])
        assert.equal(current.keeper,null)
        assert.deepEqual(Object.keys(current.results),['duel','rescue','gym','post','orchardBattle'])
        assert.deepEqual(current.players[0].owned,[17])
        assert.equal(current.tickets.length,2)
        const saved=p.waitForEvent('download')
        await p.tap('#save')
        assert.match((await saved).suggestedFilename(), /枫桥站/)
        await shot('end')
        assert.ok(lockedSeen, 'Duel evolution gates must stay locked')
        await p.tap('#ok')
        await p.tap('#journal')
        await p.waitForSelector('.book-list article')
        assert.equal(await p.locator('.book-list article').count(), 1)
        assert.doesNotMatch(await p.innerText('.book-list'), /Lv\.|EXP/)
        await shot('book')
        await p.tap('#album')
        await p.waitForSelector('.album-image')
        assert.match(await p.innerText('.entries'), /栗子在阿枫家住下/)
        await shot('memories')
        await p.tap('#lanClose')
        await p.tap('#create')
        await p.waitForSelector('#solo')
        assert.deepEqual(current.journal, {})
        await p.tap('#solo')
        for (let j = 1; j < 5; j++) {
          await waitStep(j)
          if (j === 3) {
            await p.tap('#go')
            await p.waitForSelector('#go.arrived')
            await p.tap('#go')
          } else await p.tap('#ok')
        }
        await p.tap('#pick17')
        await p.tap('#ok')
        await waitStep(6)
        assert.equal(current.journal[17].level, 1)
        assert.equal(current.journal[17].xp, 0)
        assert.deepEqual(current.journal[17].gates, [5,10])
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
