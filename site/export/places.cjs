// Takes the pictures of the places for the website from the running game and writes them to
// site/static/places/<zone id>.webp. They are committed, so this only has to run again when a map
// changes. Needs Chrome, playwright-core and the story server:
//
//     node site/export/places.cjs http://127.0.0.1:8867/ [zone id ...]
//
// Creatures are left out of the pictures: their sprites may not be part of this repository.
const { chromium } = require('playwright-core')
const fs = require('node:fs')
const path = require('node:path')

const [url = 'http://127.0.0.1:8867/', ...wanted] = process.argv.slice(2)
const OUT = path.join(__dirname, '../static/places')
const TILE = 24
// Where the camera looks, in tiles, and the time of day in minutes.
const VIEWS = {
  tide_town: [33, 29, 600],
  windmill_meadow: [33, 16, 600],
  ranch: [40, 30, 600],
  starfall_lake: [29, 38, 600],
  fog_woods: [34, 24, 600],
  shipwreck_bay: [41, 34, 600],
  red_rock_valley: [30, 22, 600],
  mist_pines: [32, 17, 600],
  north_wind: [40, 19, 600],
  maple_bridge: [30, 20, 600],
}
const EMPTY = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==', 'base64')

async function main() {
  const info = await (await fetch(url + 'info.json')).json()
  const ids = info.field.regionIds, creatures = new Set(Object.keys(info.sprites))
  const browser = await chromium.launch({ channel: 'chrome', args: ['--enable-unsafe-swiftshader'] })
  const page = await browser.newPage({ viewport: { width: 1200, height: 675 }, locale: 'zh-CN' })
  page.setDefaultTimeout(9000)
  await page.route('**/*.png', route =>
    creatures.has(path.basename(new URL(route.request().url()).pathname, '.png'))
      ? route.fulfill({ contentType: 'image/png', body: EMPTY }) : route.continue())
  // window.__scene edits every snapshot of the server before the page uses it.
  await page.route('**/game/connection.js', async route => {
    const reply = await route.fetch(), text = await reply.text(), call = 'updateSession({ state: data,'
    if (!text.includes(call)) throw Error('connection.js no longer contains ' + call)
    await route.fulfill({ response: reply, body: text.replace(call, 'updateSession({ state: window.__scene ? window.__scene(data) : data,') })
  })
  await page.goto(url)
  // The game covers the page while the battle engine gets ready.
  for (const button of ['#modeSolo', '#solo', '#pick1', '#ok']) await page.locator(button).click({ timeout: 60000 })
  await page.waitForSelector('#atlas')
  fs.mkdirSync(OUT, { recursive: true })
  for (const id of wanted.length ? wanted : Object.keys(VIEWS)) {
    const [x, y, minutes] = VIEWS[id]
    await page.evaluate(([z, pos, minutes]) => {
      window.__scene = data => {
        if (data.scene.kind !== 'field') return data
        // The two trainers stand side by side in the middle, facing the viewer.
        data.players.forEach((p, i) => Object.assign(p, { region: z, pos: [pos[0] + i * 28, pos[1]], face: 0, moving: false }))
        Object.assign(data.scene, { wild: [], people: [], goal: null, minutes })
        if (data.scene.trip) Object.assign(data.scene.trip, { sky: '晴', spots: [] })
        return data
      }
    }, [ids.indexOf(id), [x * TILE, y * TILE], minutes])
    await page.waitForTimeout(3500)
    const picture = await page.evaluate(() => new Promise(done => requestAnimationFrame(() =>
      done(document.querySelector('#world').toDataURL('image/webp', .86)))))
    fs.writeFileSync(path.join(OUT, id + '.webp'), Buffer.from(picture.split(',')[1], 'base64'))
    console.log(id)
  }
  await browser.close()
}
main().catch(error => { console.error(error); process.exit(1) })
