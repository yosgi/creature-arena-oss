// Run against a local server with an isolated Chrome profile and simulated standard gamepads.
const { chromium } = require('playwright-core')
const assert = require('node:assert/strict')
const path = require('node:path')
const url = process.argv[2] || 'http://127.0.0.1:8867/'
;(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-swiftshader'] })
  try {
    const p = await browser.newPage({ locale: 'zh-CN', viewport: { width: 980, height: 570 } })
    p.setDefaultTimeout(5000)
    const errors = []
    p.on('pageerror', e => errors.push(e.message))
    await p.addInitScript(() => {
      window.RTCPeerConnection = undefined
      const controller = index => ({
        index, connected: true, mapping: 'standard', axes: [0, 0],
        buttons: Array.from({length: 17}, () => ({pressed: false})),
      })
      window.pads = [controller(0), null, controller(2)]
      Object.defineProperty(navigator, 'getGamepads', {value: () => window.pads})
    })
    let fieldSocket, latestField, interactions = 0, rewardProbe = null
    await p.routeWebSocket('**/room', socket => {
      const server = socket.connectToServer()
      socket.onMessage(message => {
        if (JSON.parse(message).action === 'interact') interactions++
        server.send(message)
      })
      server.onMessage(message => {
        const packet = JSON.parse(message)
        if (packet.scene?.kind === 'field') {
          fieldSocket = socket
          latestField = packet
          if (rewardProbe) {
            packet.scene.people.push(rewardProbe)
            return socket.send(JSON.stringify(packet))
          }
        }
        socket.send(message)
      })
    })
    const press = async n => {
      for (const down of [true, false]) await p.evaluate(([n, down]) => {
        pads[2].buttons[n].pressed = down
        return new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve())))
      }, [n, down])
    }
    const shot = name => p.screenshot({path: path.join(__dirname, '../../build/prologue-check/gamepad-' + name + '.png')})
    await p.goto(url)
    await p.waitForSelector('#modeSolo')
    await press(0)
    await p.waitForSelector('#modeSolo.pad-focus') // wake only, no accidental confirmation
    await press(0)
    await p.waitForSelector('#solo.pad-focus')
    await press(0)
    await p.waitForSelector('#pick0')
    await p.click('#pick0')
    await p.click('#ok')
    await p.waitForSelector('#stick')
    const coords = () => p.evaluate(() => window.couchApi.info().field?.pos?.[0])
    await p.waitForFunction(() => window.couchApi.info().field?.pos?.[0])
    await press(0)
    assert.equal(await p.locator('.tut-root').count(), 0)
    const start = await coords()
    await p.evaluate(() => { pads[2].axes[0] = 1 })
    await p.waitForFunction(x => window.couchApi.info().field.pos[0][0] > x + 4, start[0])
    await p.evaluate(() => { pads[2].axes[0] = 0 })
    assert.deepEqual(start, [1044, 276])
    await p.waitForSelector('#fieldMenu[data-pad=L3]')
    await shot('field')
    const captured = structuredClone(latestField)
    const [x0, y0] = captured.players[0].pos
    captured.scene.gain = [1000, 0, 'mareep', 2, false, true, false, 2, 'befriend', false]
    rewardProbe = [0,'测试居民',8,(x0-12)/24,(y0-12)/24+.5,false,0,false]
    captured.scene.people.push(rewardProbe)
    fieldSocket.send(JSON.stringify(captured))
    await p.waitForSelector('#inspectPlace[data-slot=primary]')
    await p.waitForSelector('#catchReward.show')
    await p.waitForSelector('#catchReward .cr-actions button')
    await press(0)
    await p.waitForFunction(() => !document.querySelector('#catchReward.show'))
    assert.equal(interactions, 0, 'A must dismiss the reward before interacting')
    rewardProbe = null
    await press(10)
    await p.waitForSelector('#fieldSheet[open] #inventory')
    await shot('menu')
    assert.equal(await p.locator('#wardrobe').count(),0)
    await press(5)
    await p.waitForSelector('#wardrobe')
    assert.equal(await p.locator('#inventory').count(),0)
    assert.equal(await p.locator('#wardrobeDirection').innerText(),'正面')
    await press(2)
    await p.waitForFunction(()=>document.querySelector('#wardrobeDirection')?.textContent==='右侧')
    await press(3)
    await p.waitForFunction(()=>document.querySelector('#wardrobeDirection')?.textContent==='正面')
    await press(3)
    await p.waitForFunction(()=>document.querySelector('#wardrobeDirection')?.textContent==='左侧')
    await press(5)
    await p.waitForSelector('#crew')
    await press(4)
    await p.waitForSelector('#wardrobe')
    await press(4)
    await p.waitForSelector('#inventory')
    await press(4)
    await p.waitForSelector('#prefVolume')
    await press(4)
    await p.waitForSelector('#fullMap')
    await press(4)
    await p.waitForSelector('#guide')
    await press(10)
    await p.waitForSelector('#fieldSheet[open]', {state:'hidden'})
    await p.evaluate(() => { pads[2].buttons[14].pressed = true })
    await p.waitForFunction(() => document.querySelector('#stick div').style.transform.includes('-31px'))
    await p.evaluate(() => { pads[2] = null })
    await p.waitForFunction(() => !document.querySelector('#stick div').style.transform && !document.querySelector('[data-pad]'))
    await p.keyboard.press('l')
    await p.waitForSelector('#fieldSheet[open] #inventory')
    await p.keyboard.press('l')
    await p.waitForSelector('#fieldSheet[open]', {state:'hidden'})
    const x = (await coords())[0]
    await p.keyboard.down('d')
    await p.waitForFunction(x => window.couchApi.info().field.pos[0][0] > x + 4, x)
    await p.keyboard.up('d')
    await p.goto(new URL('couch.html', url).href)
    await p.frameLocator('#p1').locator('#explore.pad-focus').waitFor()
    await press(0)
    await p.waitForSelector('#pad1:text("手柄 3")')
    await press(0)
    await p.frameLocator('#p1').locator('#roomcode').waitFor()
    assert.deepEqual(errors, [])
    console.log('PASS gamepad: wake, confirm, movement, rewards, menus, disconnect, keyboard, couch')
  } finally {
    await browser.close()
  }
})().catch(e => { console.error(e); process.exitCode = 1 })
