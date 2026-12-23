import { COUCH_KEYS } from './pad.js'
import { dress, hop } from './speakers.js'
// 同屏双人的合并对话：两人在看同一段对话时，主机（couch.js）把两边的对话框合成屏幕底部正中的一个。
// 两边的对话仍各自留着（只是藏起来），翻页、选择照旧走各自的代码；这里只决定能不能合、对方按了之后这边跟着做什么，再把内容画出来。
import { GRUNTS } from './bay.js'

// 两边的对话能不能合成一个。能合时返回现在该停在第几步（两边取靠后的那个），不能合返回 -1。
// rows：每页「谁说的 + 内容」；stage：第几步（选项在最后一页之后另开一步的，会等于页数）；ends：最后的选项。
// 前面相同、后面因人而异的（面包带够没有），相同的部分一起看，到了不同的地方就分开。
// 道馆学徒的约战问候（gymGreeting）不合：看完就开打，一个人按了不能替另一个人应战（评审 B1）。
export function sharedStage(a, b) {
  if (!a || !b || a.id !== b.id || a.id === 'gymGreeting') return -1
  const stage = Math.max(a.stage, b.stage), short = Math.min(a.rows.length, b.rows.length)
  let same = 0
  while (same < short && a.rows[same] === b.rows[same]) same++
  const sameEnd = same === a.rows.length && same === b.rows.length && a.ends === b.ends
  return sameEnd || stage < Math.min(same, short - 1) ? stage : -1
}

// 一个人选了 cmd，另一个人这边怎么办：'same' 一起选，'close' 收起（事情已经替两人办了），'' 各选各的。
// 只有影响两个人的才一起算；花自己的东西、开自己的对战、伙伴归自己的，都不能替对方选。
const TOGETHER = {
  dismiss: 'same', continue: 'same', more: 'same', coop: 'close',
  lift: 'same', give_photo: 'same',
  'bay:later': 'same', 'bay_farewell:join': 'close', 'bay_farewell:later': 'same', 'bay:join': 'close', 'bay_homecoming:join': 'close', 'bay_homecoming:later': 'same', 'bay_carp:join': 'close', 'bay_carp:feed': 'close',
  'valley_memory:truth': 'same', 'valley_dawn:join': 'close', 'valley_dawn:later': 'same',
  'tide_quest:accept': 'close', 'tide_quest:later': 'same', 'lamplight:meet_dragon': 'close',
  // 城外雾林：走哪条路、找到脚印和雾面狐，都是两个人的事。
  'fog_bridge:straight': 'close', 'fog_bridge:detour': 'close', 'fog_lead:straight': 'close', 'fog_lead:detour': 'close',
  'fog_print0:follow': 'close', 'fog_print1:follow': 'close',
  'dragon_photo:shoot': 'same', 'lamplight:photo': 'same', 'lamplight:pet': 'close',
}
export const partnerMove = (id, cmd) => TOGETHER[id + ':' + cmd] || TOGETHER[cmd] || ''

// 画面：一个对话框，press(i) 是鼠标或触屏点了第 i 个按钮（-1 是「继续」，-2 是「返回」）。
export function createTalk(press) {
  const box = document.createElement('section')
  box.id = 'sharedTalk'
  box.hidden = true
  box.setAttribute('role', 'region')
  box.setAttribute('aria-label', '两人一起的对话')
  box.innerHTML = '<header><canvas width="48" height="48" hidden></canvas><strong></strong><small></small></header>' +
    '<p aria-live="polite"></p><footer></footer>'
  // 焦点留在原处：移到这里会让座位页失焦，清掉两人按住的键。
  box.addEventListener('pointerdown', e => e.preventDefault())
  document.body.appendChild(box)
  const [face, name, count] = box.firstChild.children, line = box.children[1], foot = box.lastChild
  let drawn = '', spoke = ''
  function button(label, i, gold, who, key = '', back = false) {
    const b = document.createElement('button')
    b.type = 'button'
    b.tabIndex = -1
    b.textContent = label
    b.classList.toggle('gold', gold)
    if (key) b.dataset.key = key
    if (i === -2 || back) b.dataset.back = ''
    for (const [seat, onPad] of who) {
      const tag = document.createElement('i')
      tag.className = 'seat' + seat
      tag.textContent = seat + 'P'
      tag.dataset.key = onPad ? 'A' : COUCH_KEYS[seat].A
      b.append(tag)
    }
    b.onclick = () => press(i)
    foot.append(b)
  }
  return {
    hide() {
      if (!box.hidden) box.hidden = true
      drawn = spoke = ''
    },
    show(a, b) {
      const at = Math.min(a.stage, a.rows.length - 1), [who, ...text] = a.rows[at].split('\n')
      const key = JSON.stringify([a.id, at, who, text, a.choices, a.cmds, a.focus, b.focus, a.pad, b.pad, a.onBack, b.onBack, !!a.face, a.speaker])
      if (key === drawn) return
      drawn = key
      const by = a.speaker || { kind: 'person', name: who, color: '' }
      dress(box, box.firstChild, name, by, by.mark, spoke !== by.kind + by.name)
      spoke = by.kind + by.name
      line.textContent = text.join('\n')
      count.textContent = a.rows.length > 1 ? at + 1 + ' / ' + a.rows.length : ''
      face.hidden = !a.face
      if (a.face) {
        const c = face.getContext('2d')
        c.imageSmoothingEnabled = false
        c.clearRect(0, 0, 48, 48)
        c.drawImage(a.face, 0, 0, 48, 48)
      }
      foot.textContent = ''
      const hint = document.createElement('span')
      // 「返回」没有命令：只是自己先走开，不算要各自选的。
      const real = a.cmds.filter(Boolean)
      hint.textContent = real.some(cmd => !partnerMove(a.id, cmd)) ? '各自选择' : real.length > 1 ? '谁选都算两个人的' : '谁按确认都行'
      foot.append(hint)
      // 确认键标在各自的光标旁边（只有「继续」时直接标在按钮上），返回键标在「返回」上。用键盘的座位写键盘上的键。
      const both = k => [...new Set([a.pad ? k : COUCH_KEYS[1][k], b.pad ? k : COUCH_KEYS[2][k]])].join(' / ')
      const on = test => [[1, a.pad], [2, b.pad]].filter(([s]) => test(s === 1 ? a : b))
      if (a.choices.length) a.choices.forEach((label, i) => button(label, i, i === 0, a.choices.length > 1 ? on(x => x.focus === i) : [], i === a.back ? both('B') : '', i === a.back))
      else button('继续　›', -1, true, [], both('A'))
      if (a.back < 0) button('返回', -2, false, a.choices.length ? on(x => x.onBack) : [], both('B'))
      box.hidden = false
    },
  }
}

// ---- 谁在说话 ----
// 名字和地点对不上的人：在哪个地点、用哪个外观画的（life.js 的 landmarks）。其他人按地点的名字找。
const CAST = {
  阿响: ['ranch_fraud', 8], 小芒: ['ranch_fraud', 9], 路过的旅人: ['ranch_fraud', 9], 黑衣人: ['lake_net', 14],
  木伯: ['north_soup', 6], 暖婆婆: ['north_soup', 13], // 热汤桌边的几位
  栖婆婆: ['fog_granny', 9], 海音: ['tide', 6], 铃野: ['wind', 9], 阿穗: ['maple', 7], 阿麦: ['maple', 11],
}
const HERDER = ['阿牧', '@12'] // 跟在玩家身后的阿牧（trip.escorts）

// 剧情地点上的人照常画，顺便记下画在哪里：以后加人、挪位置，这里不用跟着改。
// 刚开口的人轻轻跳两下：按上一帧找到的位置认出是哪一个（lastAt），记位置时仍记没跳的高度。
const lastAt = new Map()
const lift = (talks, x, top) => {
  for (const talk of talks) {
    const at = talk.who && lastAt.get(talk.who)
    if (at && Math.abs(at[0] - x) < 3 && Math.abs(at[1] - top) < 6) return hop(talk.since)
  }
  return 0
}
export function watchCast(art, talks = []) {
  const seen = []
  const lens = Object.create(art, {
    talking: { value: true },
    // 自己画人的模块（valley.js）直接报名字。
    cast: { value: (name, x, y, top) => { seen.push({ name, x, y, top }) } },
    hero: { value: (look, x, y, ...rest) => { seen.push({ look, x, y, top: y - 30 }); return art.hero(look, x, y - lift(talks, x, y - 30), ...rest) } },
    figure: { value: (look, x, y) => { seen.push({ look, x, y, top: y - 32 }) } }, // 不用精灵图、自己画的人（fog_art.js）
    sprite: { value: (key, x, y, face, anim, scale = 1, ...rest) => {
      const size = art.imgs[key + anim]?.bounds
      const top = y - (size ? size.height * scale + 3 : 30)
      seen.push({ x, y, top })
      return art.sprite(key, x, y - lift(talks, x, top), face, anim, scale, ...rest)
    } },
  })
  return { art: lens, seen }
}

// 说这句话的人头顶在哪 [x, y]；画面里没有这个人时为 null。
export function speakerAt({ who, spot, seat }, { scene, seen, forms = {}, escort = () => null, player = () => null }) {
  // 主角自己说话：标在自己头顶的名字上面。
  if (!who && seat >= 0) return player(seat)
  if (!who) return null
  // 居民头上本来就有个小气泡，标在它上面。
  const person = scene.people?.find(p => p[1] === who)
  if (person) return [person[3] * 24 + 12, person[4] * 24 - 29]
  if (scene.keeper?.[0] === who) return [scene.keeper[3] * 24 + 12, scene.keeper[4] * 24 - 27]
  const own = seen.find(d => d.name && (d.name === who || who === '屋里的人' && d.spot === spot))
  if (own) return [own.x, own.top]
  const trip = scene.trip, mate = trip?.escorts?.find(e => e[0] === HERDER[1])
  const beside = who === HERDER[0] && mate && escort(mate[1])
  if (beside) return [beside[0], beside[1] - 30]
  const staff = scene.gymStaff?.find(p => p.name === who)
  if (staff) return [staff.pos[0], staff.pos[1] - (staff.approach ? 46 : 30)]
  const spots = [...trip?.spots || []].sort((a, b) => (b.id === spot) - (a.id === spot))
  const near = (s, list, reach) => {
    const gap = d => Math.hypot(d.x - s.x * 24 - 12, d.y - s.y * 24 - 12)
    const d = list.filter(d => gap(d) < reach).sort((a, b) => gap(a) - gap(b))[0]
    return d && [d.x, d.top]
  }
  for (const s of spots) {
    // 「馆主宿岩」也是「宿岩」。道馆里陪练的伙伴不会说话，只认人。
    if (!s.name?.endsWith(who) && forms[s.form] !== who) continue
    // 本人就站在地点上，圈小一点，免得认成旁边的人。
    const at = near(s, s.kind === 'gym' ? seen.filter(d => d.look !== undefined) : seen, 40)
    if (at) return at
  }
  // 沉船湾有好几处黑衣人：说话的是正在对话的那一处（bay.js 的 GRUNTS）。
  const [id, look] = who.startsWith('黑衣人') && GRUNTS[spot] !== undefined ? [spot, GRUNTS[spot]] : CAST[who] || []
  const s = id && spots.find(s => s.id.replace('_rematch', '') === id)
  if (!s) return null
  const drawn = seen.filter(d => d.look === look)
  // 正在逃跑的人离地点很远，按外观找。
  return s.flee ? drawn[0] ? [drawn[0].x, drawn[0].top] : null : near(s, drawn, 72)
}

// 在说话的人头上标一个小感叹号。两人听同一个人说话时只标一个。
export function speakerMarks(art, t, talks, cast) {
  const done = new Set()
  for (const talk of talks) {
    const at = speakerAt(talk, cast)
    if (talk.who) lastAt.set(talk.who, at || [NaN, NaN])
    const key = at && at.map(Math.round).join()
    if (!at || done.has(key)) continue
    done.add(key)
    const x = at[0], y = at[1] - 13 + Math.sin(t * 5) * 1.2
    art.rect(x - 3, y, 6, 13, '#253342')
    // 颜色和对话框的名牌一样。
    art.rect(x - 2, y + 1, 4, 7, talk.color || '#ffda4a')
    art.rect(x - 2, y + 9, 4, 3, talk.color || '#ffda4a')
  }
}
