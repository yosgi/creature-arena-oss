const { chromium } = require('playwright-core')
require('node:fs').mkdirSync(require('node:path').join(__dirname, '../../build/prologue-check'), {
  recursive: true,
})
const url = process.argv[2] || 'http://127.0.0.1:8867'
const checkDirect = process.argv.includes('--direct')
let A, B, br
const sleep = (ms) => new Promise((r) => setTimeout(r, ms))
const click = async (p, id) => p.locator('#' + id).click({ timeout: 6000 })
const both = async (id) => Promise.all([A, B].map((p) => click(p, id)))
const shot = async (tag) =>
  Promise.all(
    [A, B].map((p, i) =>
      p.screenshot({
        animations: 'disabled',
        path: require('node:path').join(__dirname, '../../build/prologue-check', tag + i + '.png'),
      }),
    ),
  )
const scene = (p) => p.locator('#ui').getAttribute('data-kind')

;(async () => {
  br = await chromium.launch({
    channel: 'chrome',
    args: ['--enable-unsafe-swiftshader', '--disable-background-timer-throttling'],
  })
  A = await br.newPage({ viewport: { width: 1024, height: 640 } })
  B = await br.newPage({ viewport: { width: 390, height: 844 }, isMobile: true, hasTouch: true })
  for (const p of [A, B]) {
    if (checkDirect) {
      await p.addInitScript(() => {
        const create = RTCPeerConnection.prototype.createDataChannel
        RTCPeerConnection.prototype.createDataChannel = function (...args) {
          const dc = create.apply(this, args)
          window.lanFrames = 0
          dc.addEventListener('message', e => {
            if (JSON.parse(e.data).frame) window.lanFrames++
          })
          return dc
        }
      })
    }
    p.on('console', (m) => {
      if (m.type() === 'error' || m.text().includes('Godot')) console.log(m.text().slice(0, 260))
    })
    p.on('pageerror', (e) => {
      process.exitCode = 1
      console.error(e)
    })
    p.on('response', (r) => {
      if (r.status() >= 400) console.log(r.status(), r.url())
    })
  }
  await Promise.all([A, B].map((p) => p.goto(url, { waitUntil: 'networkidle' })))
  await shot('home')
  await click(A, 'create')
  await A.waitForSelector('#roomcode', { timeout: 9000 })
  await B.goto(A.url())
  await B.waitForSelector('#roomcode', { timeout: 9000 })
  if (checkDirect) {
    for (const player of [A, B])
      await player.waitForSelector('#route[data-route="local"]', { timeout: 12000 })
    console.log('Both seats connected locally')
  }
  await sleep(600)
  await shot('lobby')
  await click(B, 'look5')
  await A.fill('#name', '小林')
  await B.fill('#name', '小月')
  await both('ready')
  let retries = 0
  for (let n = 1; n < 75; n++) {
    await Promise.all(
      [A, B].map((p) =>
        p.waitForFunction((n) => Number(document.querySelector('#ui').dataset.step) === n, n, {
          timeout: 11000,
        }),
      ),
    )
    let k = await scene(A)
    console.log(n, k)
    if ([1, 3, 5, 7, 9, 11, 13, 14, 20, 21, 24, 25, 27, 28, 30, 31, 32, 35, 40, 44, 47].includes(n)) {
      await sleep(380)
      await shot('s' + n)
    }
    if (k === 'walk' || k === 'split') {
      await both('go')
      await Promise.all(
        [A, B].map((p) =>
          p.waitForFunction(() => !document.querySelector('#go').innerText.startsWith('前往'), null, {
            // The far side of the split errand takes about ten seconds on foot.
            timeout: 17000,
          }),
        ),
      )
      await both('go')
    } else if (k === 'pick') {
      await click(A, 'pick9')
      await click(B, 'pick7')
      for (const p of [A, B]) {
        if (await p.isVisible('#detail') || await p.isVisible('.picker-top small'))
          throw Error('Unexpected explanation in the partner picker')
      }
      await both('ok')
    } else if (k === 'recruit') {
      for (const player of [A, B]) {
        if (await player.locator('#lineup .empty').count() !== 2 || await player.isDisabled('#ok'))
          throw Error('One starter and two optional places expected')
      }
      await click(A, 'pick11')
      await click(A, 'pick12')
      await click(B, 'pick16')
      await B.locator('#lineup button').click()
      if (await B.getAttribute('#pick16', 'aria-pressed') !== 'false')
        throw Error('Removing a helper should also clear its card')
      await click(B, 'pick16')
      await click(B, 'pick13')
      await shot('helpers')
      await both('ok')
    } else if (k === 'signal') {
      for (let j = 0; j < 6; j++) {
        let [a, b] = j % 2 ? [B, A] : [A, B]
        await a.waitForFunction((j) => document.querySelector('.badge')?.innerText.includes(j + ' / 6'), j)
        let color = await a.innerText('.signal')
        let id = 'lamp' + '金蓝红'.indexOf(color[0])
        await click(a, id)
        if (j === 0) {
          const wrong = 'lamp' + (('金蓝红'.indexOf(color[0]) + 1) % 3)
          await click(b, wrong)
          await b.waitForSelector('#' + wrong + '[aria-pressed="true"]')
          await a.waitForSelector('#' + id + '[aria-pressed="true"]')
          await b.getByText('信号没对上').waitFor()
          await shot('mismatch')
        }
        await click(b, id)
      }
    } else if (k === 'vote') {
      await click(A, 'v0')
      await click(B, 'v1')
    } else if (k === 'duel' || k === 'rescue') {
      if (checkDirect) await Promise.all([A, B].map(p => p.evaluate(() => { window.lanFrames = 0 })))
      await Promise.all([A, B].map((p) => p.waitForSelector('.engine.active', { timeout: 65000 })))
      await sleep(5300)
      await shot('real' + k)
      const drag = async (p) => {
        const box = await p.locator('iframe').boundingBox()
        if (!box) return
        await p.mouse.move(box.x + box.width * 0.71, box.y + box.height * 0.91)
        await p.mouse.down()
        await p.mouse.move(box.x + box.width * 0.5, box.y + box.height * 0.45, { steps: 7 })
        await p.mouse.up()
      }
      await drag(A)
      await sleep(2200)
      await shot('input' + k)
      if (k === 'duel') {
        await B.reload()
        await B.waitForSelector('.engine.active', { timeout: 50000 })
        console.log('rejoin ok')
      }
      for (let j = 0; j < 430 && (await scene(A)) === k; j++) {
        if (j % 4 === 0) {
          console.log('battle active', j)
          await drag(A)
          if (k === 'rescue') await drag(B)
        }
        if (j === 6) await shot(k + 'after')
        await sleep(1200)
      }
      if ((await scene(A)) === k) throw Error('Battle did not finish')
      if (checkDirect) {
        const frames = await Promise.all([A, B].map(p => p.evaluate(() => window.lanFrames)))
        console.log('LAN battle frames', frames)
        if (!frames.every(n => n > 5)) throw Error('Expected battle frames on both local channels')
      }
      // A failed rescue stays on the same story step until both players retry.
      if ((await scene(A)) === 'retry') {
        if (++retries > 3) throw Error('Rescue retry limit reached')
        await Promise.all([A, B].map((p) => p.waitForSelector('[data-kind="retry"]')))
        await both('ok')
        await Promise.all([A, B].map((p) => p.waitForSelector('[data-kind="' + k + '"]')))
        n--
      }
    } else if (k === 'end') {
      await click(B, 'save')
      console.log('DOUBLE PASS')
      return
    } else await both('ok')
  }
  throw Error('Missing end')
})()
  .catch(async (e) => {
    process.exitCode = 1
    console.error(e)
    if (B) {
      console.log(await B.locator('body').innerText())
      await shot('err')
    }
  })
  .finally(() => br?.close())
