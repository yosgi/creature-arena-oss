// Who is speaking: name to colour and portrait, used by name tags, dialogue and choice borders,
// speaker marks and the journal's people cards. New stories need no entry: an unknown name gets a
// fixed colour from PALETTE and faceOf finds a portrait among residents, cards, spots and forms. To
// fix a colour for a regular, add a line to SPEAKERS; look is optional. Colours are light, with
// dark text (INK) on the tag; test_speakers.py checks contrast and separation for colour-blind
// players. look is a character look, [look, outfit], a form name for creatures, granny (fog_art.js)
// or @name for villagers drawn by portrait in valley.js. People are found by their name in the source
// language in every language (idOf in i18n.js).
import { tr, idOf } from './i18n.js'
export const INK = '#10242b'
// The two heroes keep the game's 1P gold and 2P blue, as on name tags, cursors and key labels.
export const PLAYER_COLORS = ['#ffe58a', '#9beaff']
export const SPEAKERS = {
  乔叔: { color: '#f7a476', look: 10 },
  老汀: { color: '#b9c98a', look: [20, 'fisher'] },
  麦子: { color: '#f2c27a', look: [11, 'baker'] },
  弥生: { color: '#cdb0f0', look: [9, 'grandpa'] },
  石花: { color: '#ff9b76', look: [1, 'tide_shelly'] },
  阿夯: { color: '#8e9fcc', look: [4, 'tide_hank'] },
  梭婆婆: { color: '#9cd3c4', look: [0, 'tide_nettie'] },
  老帆: { color: '#91b0f1', look: [4, 'tide_skipper'] },
  禾伯: { color: '#c7e69e', look: [0, 'tide_farmer'] },
  小枣: { color: '#ff8f8a', look: [3, 'tide_juju'] },
  滴滴: { color: '#ffb346', look: [3, 'tide_pitter'] },
  哒哒: { color: '#7ad5a1', look: [0, 'tide_patter'] },
  蓝姨: { color: '#a7b0ff', look: [5, 'tide_indigo'] },
  绒爷爷: { color: '#e29fa3', look: [2, 'tide_woolsey'] },
  阿笺: { color: '#4fc6c7', look: [7, 'tide_penny'] },
  刨子叔: { color: '#dba95f', look: [6, 'tide_dowell'] },
  摊主: { color: '#fd7c46', look: [6, 'tide_cook'] },
  海音: { color: '#68ffed', look: 16 },
  小穗: { color: '#ffa9c6', look: 18 },
  阿牧: { color: '#bfd75a', look: 12 },
  阿响: { color: '#ff9c8f', look: 8 },
  小芒: { color: '#d6b6ff', look: 22 },
  路过的旅人: { color: '#d6b6ff', look: 22 },
  棉婆婆: { color: '#e9b6da', look: [3, 'granny'] },
  老杜: { color: '#c9a174', look: [0, 'explorer'] },
  团嫂: { color: '#ffa065', look: [3, 'baker'] },
  小豆: { color: '#93e597', look: [5, 'fisher'] },
  浮伯: { color: '#f0a894', look: [4, 'lake_bobber'] },
  沉叔: { color: '#9cc4d4', look: [0, 'lake_sinker'] },
  苇姨: { color: '#c4d28a', look: [5, 'lake_sedge'] },
  阿勺: { color: '#a8b8f4', look: [3, 'lake_dipper'] },
  蒲爷爷: { color: '#b8d8e8', look: [0, 'grandpa'] },
  阿垛: { color: '#e8c25a', look: [4, 'explorer'] },
  麦粒: { color: '#ffd9a0', look: [2, 'fisher'] },
  小树: { color: '#a4d7a0', look: 6 },
  铃野: { color: '#a7efc0', look: 9 },
  阿穗: { color: '#ffb656', look: 17 },
  阿麦: { color: '#d3c499', look: 11 },
  阿枫: { color: '#ff9a70' },
  水君: { color: '#8ab4ff', look: 'suicune' },
  电龙: { color: '#ffc02e', look: 'ampharos' },
  拉普拉斯: { color: '#51a6cc', look: 'lapras' },
  黑衣人: { color: '#dae1d7', look: 14 },
  黑衣人头目: { color: '#8f97b8', look: 15 },
  栖婆婆: { color: '#949bf8', look: 'granny' },
  双弹瓦斯: { color: '#e6a0f1', look: 'weezing' },
  槐叔: { color: '#adc07a', look: 8 },
  雾见: { color: '#9cadbd' },
  海生婶: { color: '#fc9daf', look: [3, 'baker'] },
  老船工: { color: '#a8b788', look: [4, 'fisher'] },
  阿满: { color: '#dba565', look: [0, 'explorer'] },
  豆包: { color: '#eba753', look: 19 },
  阿影: { color: '#b59af0', look: 'gengar' },
  木伯: { color: '#bea17a', look: 20 },
  铁叔: { color: '#db8356', look: [6, 'knight'] },
  小棠: { color: '#fe9dcb', look: [3, 'rose_dress'] },
  秋嫂: { color: '#b7d68b', look: [7, 'green_dress'] },
  暖婆婆: { color: '#bcb6ee', look: 13 },
  绯婆婆: { color: '#e9bfb2', look: '@绯婆婆' }, // i18n: skip
  阿禄: { color: '#d3a748', look: '@阿禄' }, // i18n: skip
  阿谷: { color: '#9cce88', look: '@阿谷' }, // i18n: skip
  孩子: { color: '#b9f7d7', look: '@孩子' }, // i18n: skip
  旅人: { color: '#a5aab5', look: '@旅人' }, // i18n: skip
  借住的旅人: { color: '#a5aab5', look: '@旅人' }, // i18n: skip
  九尾: { color: '#fcaf07', look: 'ninetales' },
  林知夏: { color: '#a1cebb' },
  糖饼婆婆: { color: '#ed809a' },
  小画家: { color: '#ffb095' },
  坐过站的爷爷: { color: '#8ca0e7' },
  岚: { color: '#79c2a1' },
  宿岩: { color: '#d0a08a' },
  苔衣: { color: '#9ed07a' },
  豆丁: { color: '#8fd0d8', look: [2, 'labcoat'] },
  小影: { color: '#c9a2ea', look: [5, 'purple_dress'] },
  鱼丸: { color: '#f0cf5a', look: [1, 'fisher'] },
  面团: { color: '#f3d3a2', look: [3, 'baker'] },
  薄荷: { color: '#8ee0b0', look: [7, 'green_dress'] },
  枫婆婆: { color: '#f0a070', look: [4, 'granny'] },
}
export const PALETTE = ['#ffb59a', '#9fe0a0', '#e6b3f2', '#d9a860', '#5fd0bd', '#ff9fb4', '#a9b4ff', '#c3d470', '#f29a5e', '#c9d2dc']

// A title before a name is still the same person ("Leader Lingye" is Lingye), but "a letter from
// Haiyin" is a thing, not Haiyin.
const entry = name => {
  const plain = name.replace(/^(馆主|首领|店长)[ ·]*/, '')
  return Object.hasOwn(SPEAKERS, plain) ? SPEAKERS[plain] : null
}
export function speakerColor(name) {
  const known = entry(name)
  if (known) return known.color
  let n = 7
  for (const ch of name) n = (n * 31 + ch.codePointAt(0)) >>> 0
  return PALETTE[n % PALETTE.length]
}
const sameName = (long, name) => long === name || !!long?.endsWith(name) || !!name?.endsWith(long || '\0')

// What to draw as portrait: a look, [look, outfit], a form name or 'granny'; null if nothing fits.
// scene is the current state, cards the journal's people (index.people), forms the display names of
// forms, form the one belonging to this dialogue.
export function faceOf(name, { scene, cards, forms, form } = {}) {
  const known = entry(name)
  if (known?.look != null) return known.look
  const person = scene?.people?.find(p => (p[8] ?? p[1]) === name)
  if (person) return person[2]
  const card = Object.values(cards || {}).find(c => idOf(c) === name)
  if (card) return card.look
  const staff = scene?.gymStaff?.find(p => idOf(p) === name)
  if (staff) return staff.look
  const spot = scene?.trip?.spots?.find(s => s.trainer != null && sameName(idOf(s), name))
  if (spot) return spot.outfit ? [spot.trainer, spot.outfit] : spot.trainer
  const kind = Object.keys(forms || {}).find(k => forms[k] === name)
  return kind || form || null
}

// Who says this line. kind: player; person, for others and creatures; narrator; scene, for
// descriptions nobody speaks (signs, photos). title is the dialogue's title: a name equal to it
// without a portrait is a thing. ctx.shown is the name in the player's language.
export function describe(name, title, ctx = {}) {
  if (!name || name === '旁白') return { kind: 'narrator', id: '旁白', name: tr('旁白'), color: '', look: null } // i18n: skip
  const id = name, shown = ctx.shown || name
  const seat = ctx.players ? ctx.players.findIndex(p => idOf(p) === name) : -1
  if (seat >= 0) return { kind: 'player', id, name: shown, seat, color: PLAYER_COLORS[seat], look: ctx.players[seat] }
  if (name === '？？？') return { kind: 'person', id, name: shown, color: '#8a86b8', look: 'shadow' }
  const look = faceOf(name, ctx)
  if (look == null && name === title) return { kind: 'scene', id, name: shown, color: '', look: null }
  return { kind: 'person', id, name: shown, color: speakerColor(name), look }
}

// Style tag, border and text for the speaker, with a small motion when the speaker changes. marker
// is the small label after the name (1P, 2P, you).
export function dress(box, header, tag, who, marker = '', changed = false) {
  box.dataset.voice = who.kind
  if (who.color) box.style.setProperty('--speaker', who.color)
  else box.style.removeProperty('--speaker')
  tag.classList.add('speakerTag')
  tag.textContent = who.name
  if (marker) {
    const small = tag.ownerDocument.createElement('em')
    small.textContent = marker
    tag.append(small)
  }
  header.classList.remove('speakerIn')
  if (!changed) return
  void header.offsetWidth
  header.classList.add('speakerIn')
}

// Without a portrait, show the first character of the name on a disc in the tag's colour.
// Someone nobody has seen yet: a dark figure with two pale eyes.
export function shadow(canvas) {
  const g = canvas.getContext('2d'), n = canvas.width / 48
  g.setTransform(n, 0, 0, n, 0, 0)
  g.fillStyle = '#2b2a44'
  g.fillRect(0, 0, 48, 48)
  g.fillStyle = '#12111f'
  g.beginPath()
  g.arc(24, 21, 11, 0, 7)
  g.ellipse(24, 47, 18, 15, 0, 0, 7)
  g.fill()
  g.fillStyle = '#e9e6ff'
  for (const x of [19, 27]) g.fillRect(x, 20, 3, 4)
  g.setTransform(1, 0, 0, 1, 0, 0)
}
export function initial(canvas, who) {
  const g = canvas.getContext('2d'), n = canvas.width
  g.clearRect(0, 0, n, canvas.height)
  g.fillStyle = who.color
  g.beginPath()
  g.arc(n / 2, n / 2, n / 2 - 3, 0, Math.PI * 2)
  g.fill()
  g.fillStyle = INK
  g.font = '700 ' + Math.round(n * .5) + "px system-ui,'PingFang SC',sans-serif"
  g.textAlign = 'center'
  g.textBaseline = 'middle'
  g.fillText([...who.name][0], n / 2, n / 2 + 1)
}

// Two small hops on the map when someone starts speaking. since is that moment in ms, comparable
// across pages. Returns the lift in pixels.
const HOP = 620
const still = globalThis.matchMedia?.('(prefers-reduced-motion: reduce)')
export function hop(since, now = performance.timeOrigin + performance.now()) {
  const p = (now - since) / HOP
  return !(p > 0 && p < 1) || still?.matches ? 0 : Math.round(Math.abs(Math.sin(p * Math.PI * 2)) * 6 * (1 - p * .5))
}
