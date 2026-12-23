// 谁在说话：名字 → 颜色和头像。对话框的名牌和边、选项的边、头顶的感叹号、手记的人物卡都从这里取。
// 新剧情不用登记：表里没有的名字自动从 PALETTE 里固定分到一个颜色，头像从居民、人物卡、地点或图鉴里找（faceOf）。
// 想给常出场的人定一个颜色，就在 SPEAKERS 加一行；look 可以不写，照样去找。color 都是浅色：名牌上压深色字（INK），test_speakers.py 核对对比度和色弱下的区别。
// look：人物外观号，换了衣服的写 [外观号, 衣服]；伙伴写形态名；granny 是自己画的头像（fog_art.js）；@名字 是赤岩谷自己画的村民（valley.js 的 portrait）。
export const INK = '#10242b'
// 两位主角用游戏里一直在用的 1P 金、2P 蓝（头顶名字、光标、键位小标都是这两种）。
export const PLAYER_COLORS = ['#ffe58a', '#9beaff']
export const SPEAKERS = {
  乔叔: { color: '#f7a476', look: 10 },
  海音: { color: '#68ffed', look: 6 },
  小穗: { color: '#ffa9c6', look: 5 },
  阿牧: { color: '#bfd75a', look: 12 },
  阿响: { color: '#ff9c8f', look: 8 },
  小芒: { color: '#d6b6ff', look: 9 },
  路过的旅人: { color: '#d6b6ff', look: 9 },
  棉婆婆: { color: '#e9b6da', look: [7, 'purple_dress'] },
  老杜: { color: '#c9a174', look: [0, 'explorer'] },
  团嫂: { color: '#ffa065', look: [3, 'baker'] },
  小豆: { color: '#93e597', look: [5, 'fisher'] },
  铃野: { color: '#a7efc0', look: 9 },
  阿穗: { color: '#ffb656', look: 7 },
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
  豆包: { color: '#eba753', look: 3 },
  阿影: { color: '#b59af0', look: 'gengar' },
  木伯: { color: '#bea17a', look: 6 },
  铁叔: { color: '#db8356', look: [6, 'knight'] },
  小棠: { color: '#fe9dcb', look: [3, 'rose_dress'] },
  秋嫂: { color: '#b7d68b', look: [7, 'green_dress'] },
  暖婆婆: { color: '#bcb6ee', look: 13 },
  绯婆婆: { color: '#e9bfb2', look: '@绯婆婆' },
  阿禄: { color: '#d3a748', look: '@阿禄' },
  阿谷: { color: '#9cce88', look: '@阿谷' },
  孩子: { color: '#b9f7d7', look: '@孩子' },
  旅人: { color: '#a5aab5', look: '@旅人' },
  借住的旅人: { color: '#a5aab5', look: '@旅人' },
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

// 「馆主 铃野」和「铃野」是同一个人；「海音的来信」是东西，不算海音。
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

// 头像用什么画：外观号、[外观号, 衣服]、形态名或 'granny'；找不到返回 null。
// scene 是当前画面的状态，cards 是手记的人物卡（index.people），forms 是形态的中文名，form 是这段对话自带的形态。
export function faceOf(name, { scene, cards, forms, form } = {}) {
  const known = entry(name)
  if (known?.look != null) return known.look
  const person = scene?.people?.find(p => p[1] === name)
  if (person) return person[2]
  const card = Object.values(cards || {}).find(c => c.name === name)
  if (card) return card.look
  const staff = scene?.gymStaff?.find(p => p.name === name)
  if (staff) return staff.look
  const spot = scene?.trip?.spots?.find(s => s.trainer != null && sameName(s.name, name))
  if (spot) return spot.outfit ? [spot.trainer, spot.outfit] : spot.trainer
  const kind = Object.keys(forms || {}).find(k => forms[k] === name)
  return kind || form || null
}

// 这一句是谁说的。kind：player 主角、person 别人和伙伴、narrator 旁白、scene 没人说话的地点说明（路牌、旧照片）。
// title 是这段对话的标题：名字就是标题、又找不到头像的，是东西不是人。
export function describe(name, title, ctx = {}) {
  if (!name || name === '旁白') return { kind: 'narrator', name: '旁白', color: '', look: null }
  const seat = ctx.players ? ctx.players.findIndex(p => p?.name === name) : -1
  if (seat >= 0) return { kind: 'player', name, seat, color: PLAYER_COLORS[seat], look: ctx.players[seat] }
  const look = faceOf(name, ctx)
  if (look == null && name === title) return { kind: 'scene', name, color: '', look: null }
  return { kind: 'person', name, color: speakerColor(name), look }
}

// 把名牌、边和字的样子换成这个人的。换了人时名牌和头像动一下。marker 是名字后面的小标（1P / 2P / 你）。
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

// 没有头像的人：圆底写名字的第一个字，颜色和名牌一样，不留空。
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

// 刚轮到他开口时在地图上轻轻跳两下。since 是开口的时刻（毫秒，跨页可比）。返回这一刻该抬高几像素。
const HOP = 620
const still = globalThis.matchMedia?.('(prefers-reduced-motion: reduce)')
export function hop(since, now = performance.timeOrigin + performance.now()) {
  const p = (now - since) / HOP
  return !(p > 0 && p < 1) || still?.matches ? 0 : Math.round(Math.abs(Math.sin(p * Math.PI * 2)) * 6 * (1 - p * .5))
}
