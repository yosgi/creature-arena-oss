import { COUCH_KEYS, gamepads } from './pad.js'
import { dress, hop } from './speakers.js'
import { dim, finish, reveal } from './reveal.js'
import { SLOTS, caps, drawChoices, paintChoices } from './choices.js'
// Shared dialogue in couch play: when both players see the same conversation, the host (couch.js)
// shows one box at the bottom centre. Both original boxes stay alive but hidden, and paging and
// choices still run through their own code. This module decides whether to merge and what the other
// side does, and draws the box. It also finds who is speaking on the map.
import { tr, idOf } from './i18n.js'
import { GRUNTS } from './bay.js'

// Whether two dialogues can merge: the step to show (the later one), or -1. rows holds speaker and
// text per page; stage is the step, equal to the number of pages when the choices have their own
// step; ends are the final choices. Dialogues that only differ further on are read together up to
// there. A trainee's challenge (gymGreeting) never merges, because closing it starts a battle and
// nobody may accept for someone else.
export function sharedStage(a, b) {
  if (!a || !b || a.id !== b.id || a.id === 'gymGreeting') return -1
  const stage = Math.max(a.stage, b.stage), short = Math.min(a.rows.length, b.rows.length)
  let same = 0
  while (same < short && a.rows[same] === b.rows[same]) same++
  const sameEnd = same === a.rows.length && same === b.rows.length && a.ends === b.ends
  return sameEnd || stage < Math.min(same, short - 1) ? stage : -1
}

// Whether a talk both read waits, because one of them still looks at the card of a new partner: the box for
// both lies over the lower half of both cards.
export const waitsForCard = (stage, ...cards) => stage >= 0 && cards.some(Boolean)

// A talk that just went on where it was left (dialogue.js) must not carry along a friend who has not
// read so far: both then go on where that one is. Else the later page counts, as always.
export const goOnFrom = (a, b) => ((a.stage > b.stage ? a : b).wentOn ? Math.min : Math.max)(a.stage, b.stage)

// What the other player does when one picks cmd: 'same' picks it too, 'close' closes (settled for
// both), '' keeps choosing. Only choices about both players count: spending, own battles and own
// creatures are never decided for someone else.
const TOGETHER = {
  dismiss: 'same', continue: 'same', more: 'same', coop: 'close',
  lift: 'same', give_photo: 'same',
  'bay:later': 'same', 'bay_farewell:join': 'close', 'bay_farewell:later': 'same', 'bay:join': 'close', 'bay_homecoming:join': 'close', 'bay_homecoming:later': 'same', 'bay_carp:join': 'close',
  'valley_memory:truth': 'same',
  'tide_quest:accept': 'close', 'tide_quest:later': 'same', 'lamplight:meet_dragon': 'close',
  // Misty Pines: the way to take, tracks and the Hazefox concern both.
  'fog_bridge:straight': 'close', 'fog_bridge:detour': 'close', 'fog_lead:straight': 'close', 'fog_lead:detour': 'close',
  'fog_print0:follow': 'close', 'fog_print1:follow': 'close',
  'tide_letter:write': 'close', 'tide_letter:later': 'close',
  'dragon_photo:shoot': 'same', 'lamplight:photo': 'same', 'lamplight:pet': 'close',
}
// All answers in the columns that the hidden pages use too, so that a cursor moves as it is seen.
export function grid(a, b, press) {
  const all = document.createElement('div')
  all.className = 'storyChoices grid'
  a.choices.forEach((label, n) => {
    if (n === a.back) return
    const one = document.createElement('button')
    one.type = 'button'
    one.tabIndex = -1
    one.textContent = label
    one.classList.toggle('at1', a.focus === n)
    one.classList.toggle('at2', b.focus === n)
    one.onclick = () => press(n)
    all.append(one)
  })
  return all
}
export const partnerMove = (id, cmd) => TOGETHER[id + ':' + cmd] || TOGETHER[cmd] || ''
// Whether each chooses alone on a page with these answers: at least one of them is for whoever picks it.
// "Back" has no command: you only leave, so it does not count as a separate choice.
export const eachAlone = (id, cmds) => cmds.some(cmd => cmd && !partnerMove(id, cmd))
// What the friend's page does when cmd was picked on the page both read. Where each chooses alone it stays as it is,
// as on two devices: what is over for both the server closes itself. Where one answer counts for both, a friend who
// is holding another one (holds: which) finishes it, unless that only leaves. An invitation still takes the place of
// their page: that is where they answer it. heard: one of them began the talk and the other reads along
// (dialogue.py: keep_page).
const LEAVES = /^(later|dismiss|awake|leave|no|bye)$/
export const friendMove = (id, cmd, cmds, holds, heard) =>
  cmd !== 'coop' && (!heard && eachAlone(id, cmds) || holds && holds !== cmd && cmd !== 'fight' && !LEAVES.test(holds)) ? ''
    : heard && cmd !== 'dismiss' ? 'mirror' : partnerMove(id, cmd)

// The box. press(i) reports a click or tap on button i; -1 is "continue", -2 is "back".
export function createTalk(press, seats = () => []) {
  const box = document.createElement('section')
  box.id = 'sharedTalk'
  box.hidden = true
  box.setAttribute('role', 'region')
  box.setAttribute('aria-label', tr('两人一起的对话'))
  box.innerHTML = '<header><canvas width="48" height="48" hidden></canvas><strong></strong><small></small></header>' +
    '<p aria-live="polite"></p><footer></footer>'
  // Keep the focus where it is: taking it blurs the seat page, which drops both players' held keys.
  box.addEventListener('pointerdown', e => e.preventDefault())
  document.body.appendChild(box)
  const [face, name, count] = box.firstChild.children, line = box.children[1], foot = box.lastChild
  let drawn = '', spoke = '', told = ''
  // One button with its keys in front, as in the rows of choices.js.
  function button(label, i, gold, slot, keys) {
    const b = document.createElement('button')
    b.type = 'button'
    b.tabIndex = -1
    b.className = gold ? 'talkOn' : 'pickLeave'
    b.append(caps(keys, slot), label)
    b.onclick = () => press(i)
    foot.append(b)
  }
  let picking = null, litAt = 0
  // The page that speaks for the box: of whoever decides alone while the friend is not there, else the first.
  const speaker = () => seats().find(seat => seat?.holds?.().own) || seats()[0]
  requestAnimationFrame(function draw() {
    if (picking && !box.hidden) {
      const [one, two] = seats().map(seat => seat?.holds?.())
      // A decision of both comes from the server and is the same on both pages.
      const rows = [...(one?.view || []), ...(two?.view || [])]
      const holds = rows.filter((row, n) => rows.findIndex(other => other.seat === row.seat) === n)
      if (one) paintChoices(box, holds, one.names, (two?.stuck || two?.own && !one.stuck ? two : one).hint(picking.say))
    }
    requestAnimationFrame(draw)
  })
  return {
    hide() {
      picking = null
      if (!box.hidden) box.hidden = true
      drawn = spoke = told = ''
    },
    show(a, b) {
      // With two controllers both seats read A / B, also before the second one was first pressed.
      if (gamepads().filter(pad => pad?.connected).length > 1) {
        const own = { a: 'A', b: 'B', y: 'Y', x: 'X', start: 'Start' }
        ;[a, b] = [a, b].map(one => ({ ...one, pad: true, picks: one.picks && { ...one.picks, keys: { ...own, leave: one.picks.out === 'start' ? 'Start' : 'X' } } }))
      }
      const at = Math.min(a.stage, a.rows.length - 1), [who, ...text] = a.rows[at].split('\n')
      const key = JSON.stringify([a.id, at, who, text, a.choices, a.cmds, a.pad, b.pad, a.mirror, b.mirror, a.keep, b.keep, a.hush, a.picks, b.picks, a.focus, b.focus, !!a.face, a.speaker])
      if (key === drawn) {
        if ((a.early || b.early) && performance.now() < litAt) finish(box), litAt = 0
        return
      }
      drawn = key
      box.classList.toggle('hushed', !!a.hush)
      const by = a.speaker || { kind: 'person', name: who, color: '' }
      dress(box, box.firstChild, name, by, by.mark, spoke !== by.kind + by.name)
      spoke = by.kind + by.name
      const words = a.id + at + text
      if (words !== told) {
        // At once only when both pages show it at once.
        const hold = reveal(line, text.join('\n'), a.left === undefined ? undefined : !(a.left || b.left))
        dim(box, hold)
        litAt = performance.now() + hold
      } else if (performance.now() > litAt) dim(box, 0) // a redraw must not dim the buttons again
      told = words
      count.textContent = a.rows.length > 1 ? at + 1 + ' / ' + a.rows.length : ''
      face.hidden = !a.face
      if (a.face) {
        const c = face.getContext('2d')
        c.imageSmoothingEnabled = false
        c.clearRect(0, 0, 48, 48)
        c.drawImage(a.face, 0, 0, 48, 48)
      }
      foot.textContent = ''
      box.querySelector('.answers')?.remove()
      box.querySelector('.grid')?.remove()
      const real = a.cmds.filter(Boolean)
      const own = !(a.mirror || b.mirror) && eachAlone(a.id, real)
      picking = a.picks && b.picks ? { say: own ? tr('长按按键来选，各选各的') : real.includes('coop') ? tr('长按按键来选，一起上会先问好友') : tr('长按按键来选，谁选都算两个人的') } : null
      box.classList.toggle('picking', !!picking)
      if (picking) {
        const keys = slot => [...new Set([a, b].map(one => one.picks.keys[slot === a.picks.out ? 'leave' : slot]))]
        const both = act => { for (const seat of a.picks.joint ? [speaker()] : seats()) act(seat) }
        drawChoices(box, a.picks.rows, keys, n => speaker()?.holdChoice(n), a.picks.way ? [a.picks.way, () => both(seat => seat?.leaveTalk()), a.picks.out] : null)
        box.hidden = false
        return
      }
      const hint = document.createElement('span')
      hint.textContent = own ? tr('各自选择') : real.length > 1 ? tr('谁选都算两个人的') : tr('谁按确认都行')
      foot.append(hint)
      // The keys of both seats: one when they are the same (two controllers).
      const keys = k => [...new Set([a.pad ? k : COUCH_KEYS[1][k], b.pad ? k : COUCH_KEYS[2][k]])]
      const go = a.choices.findIndex((label, n) => n !== a.back)
      // More answers than keys: all of them, with the cursor of each player.
      const many = a.cmds.filter((cmd, n) => cmd && n !== a.back).length > SLOTS.length
      box.classList.toggle('many', many)
      if (many) foot.before(grid(a, b, press))
      if (many) button(tr('确认'), a.focus, true, 'a', keys('A'))
      else button(go < 0 ? tr('继续　›') : a.choices[go], go, true, 'a', keys('A'))
      if (!(a.keep || b.keep)) button(a.back < 0 ? tr('返回') : a.choices[a.back], a.back < 0 ? -2 : a.back, false, 'b', keys('B'))
      if (many) {
        foot.lastChild.classList.toggle('at1', a.onBack)
        foot.lastChild.classList.toggle('at2', b.onBack)
      }
      box.hidden = false
    },
  }
}

// ---- Who is speaking ----
// People whose name differs from their spot: where they are drawn and with which look (landmarks in
// life.js). Everyone else is found by the spot's name.
const CAST = {
  阿响: ['ranch_fraud', 8], 小芒: ['ranch_fraud', 22], 路过的旅人: ['ranch_fraud', 22], 黑衣人: ['lake_net', 14],
  栖婆婆: ['fog_granny', 9], 海音: ['tide', 16], 铃野: ['wind', 9], 阿穗: ['maple', 17], 阿麦: ['maple', 11],
}
const HERDER = ['阿牧', '@12'] // i18n: skip, the herder following a player (trip.escorts)

// Draw people at story spots as usual while noting where, so new or moved people need no change
// here. Whoever starts speaking hops twice: last frame's position (lastAt) tells who it is, and the
// noted height excludes the hop.
const lastAt = new Map()
// Where those who speak stood in the last frame: [x, y] of the feet.
export const speakersSeen = talks => talks.map(o => o.who && lastAt.get(o.who)).filter(at => at && !Number.isNaN(at[0])).map(([x, top]) => [x, top + 30])
// The boxes of those a talk is about, as they were drawn last: whoever speaks, and whoever or whatever
// stands at the spot of the talk (a sleeping Snorlax says nothing). [{ box, face }]
const about = new Map(), FRESH = 500 // ms
const aboutKey = ({ who, spot }) => (who || '') + '|' + (spot || '')
export function subjectsOf(talk) {
  const got = talk && about.get(aboutKey(talk))
  return got && performance.now() - got.at < FRESH ? got.list : []
}
function noteAbout(talk, at, { scene, seen }) {
  const list = [], add = q => { if (!list.some(o => o.box.every((v, i) => v === q.box[i]))) list.push(q) }
  if (at && talk.who) {
    const own = seen.find(d => d.x === at[0] && d.top === at[1])
    add({ box: own?.box || [at[0] - 12, at[1], at[0] + 12, at[1] + 33], face: own?.face })
  }
  const s = talk.spot && scene.trip?.spots?.find(q => q.id === talk.spot)
  if (s) {
    const x = s.px ?? s.x * 24 + 12, y = s.py ?? s.y * 24 + 12, far = d => Math.hypot(d.x - x, d.y - y)
    const own = seen.filter(d => d.box && far(d) < 40).sort((a, b) => far(a) - far(b))[0]
    add(own ? { box: own.box, face: own.face } : { box: s.form ? [x - 26, y - 56, x + 26, y + 6] : s.trainer != null ? [x - 12, y - 32, x + 12, y + 3] : [x - 14, y - 18, x + 14, y + 10] })
  }
  if (list.length) about.set(aboutKey(talk), { list, at: performance.now() })
  if (about.size > 40) about.delete(about.keys().next().value)
}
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
    // Gestures that belong to the line on screen (ranch_stage.py).
    acts: { value: talks.map(talk => talk.act).filter(Boolean) },
    // Modules that draw people themselves (valley.js) report the name.
    cast: { value: (name, x, y, top) => { seen.push({ name, x, y, top }) } },
    hero: { value: (look, x, y, ...rest) => { seen.push({ look, x, y, top: y - 30, box: [x - 12, y - 32, x + 12, y + 3] }); return art.hero(look, x, y - lift(talks, x, y - 30), ...rest) } },
    figure: { value: (look, x, y) => { seen.push({ look, x, y, top: y - 32, box: [x - 12, y - 34, x + 12, y + 3] }) } }, // people drawn without sprites (fog_art.js)
    sprite: { value: (key, x, y, face, anim, scale = 1, ...rest) => {
      const size = art.imgs[key + anim]?.bounds
      const top = y - (size ? size.height * scale + 3 : 30)
      const half = (size?.width || 28) * scale / 2
      seen.push({ x, y, top, face, box: [x - half, top, x + half, y + 2] })
      return art.sprite(key, x, y - lift(talks, x, top), face, anim, scale, ...rest)
    } },
  })
  return { art: lens, seen }
}

// Top of the speaker's head [x, y], or null when not in view.
export function speakerAt({ who, spot, seat }, { scene, seen, forms = {}, escort = () => null, player = () => null }) {
  // A player speaking is marked above their own name.
  if (!who && seat >= 0) return player(seat)
  if (!who) return null
  // Residents already have a bubble; mark above it.
  const person = scene.people?.find(p => (p[8] ?? p[1]) === who)
  if (person) return [person[3] * 24 + 12, person[4] * 24 - 29]
  if ((scene.keeper?.[6] ?? scene.keeper?.[0]) === who) return [scene.keeper[3] * 24 + 12, scene.keeper[4] * 24 - 27]
  const own = seen.find(d => d.name && (d.name === who || who === '屋里的人' && d.spot === spot))
  if (own) return [own.x, own.top]
  const trip = scene.trip, mate = trip?.escorts?.find(e => e[0] === HERDER[1])
  const beside = who === HERDER[0] && mate && escort(mate[1])
  if (beside) return [beside[0], beside[1] - 30]
  const staff = scene.gymStaff?.find(p => idOf(p) === who)
  if (staff) return [staff.pos[0], staff.pos[1] - (staff.approach ? 46 : 30)]
  const spots = [...trip?.spots || []].sort((a, b) => (b.id === spot) - (a.id === spot))
  const near = (s, list, reach) => {
    const gap = d => Math.hypot(d.x - s.x * 24 - 12, d.y - s.y * 24 - 12)
    const d = list.filter(d => gap(d) < reach).sort((a, b) => gap(a) - gap(b))[0]
    return d && [d.x, d.top]
  }
  for (const s of spots) {
    // A name after a title is the same person. Sparring creatures in gyms do not speak, so match
    // people only.
    if (!idOf(s)?.endsWith(who) && forms[s.form] !== who) continue
    // They stand on the spot itself, so search a small circle to avoid whoever is next to them.
    const at = near(s, s.kind === 'gym' ? seen.filter(d => d.look !== undefined) : seen, 40)
    if (at) return at
  }
  // Shipwreck Bay has several grunts; the speaker is the one at the spot in dialogue (GRUNTS in
  // bay.js).
  const [id, look] = who.startsWith('黑衣人') && GRUNTS[spot] !== undefined ? [spot, GRUNTS[spot]] : CAST[who] || []
  const s = id && spots.find(s => s.id.replace('_rematch', '') === id)
  if (!s) return null
  const drawn = seen.filter(d => d.look === look)
  // Someone fleeing is far from the spot; find them by look.
  return s.flee ? drawn[0] ? [drawn[0].x, drawn[0].top] : null : near(s, drawn, 72)
}

const OUTWARD = new Set(['maple_rails']) // talks in which both look at the distance, not at each other
// The way somebody at (x, y) looks while a line is on screen: to whoever speaks, or to the thing the
// story tells about. Null: as they stand. spot: its middle in pixels; players: where both stand.
export function lookAt(talk, i, [x, y], players, spot) {
  if (OUTWARD.has(talk.spot)) return null
  const said = talk.who && lastAt.get(talk.who), mate = !talk.who && talk.seat === 1 - i && players[1 - i]
  const to = mate || (said && !Number.isNaN(said[0]) ? [said[0], said[1] + 32] : spot)
  if (!to) return null
  const dx = to[0] - x, dy = to[1] - y, far = Math.hypot(dx, dy)
  return far < 5 || far > 170 ? null : (Math.round(Math.atan2(-dx, dy) * 4 / Math.PI) + 8) % 8
}

// A small mark above whoever speaks, only one when both players listen to the same person.
export function speakerMarks(art, t, talks, cast) {
  const done = new Set()
  for (const talk of talks) {
    const at = speakerAt(talk, cast)
    if (talk.who) lastAt.set(talk.who, at || [NaN, NaN])
    noteAbout(talk, at, cast)
    const key = at && at.map(Math.round).join()
    if (!at || done.has(key)) continue
    done.add(key)
    // Whoever stands just behind the speaker keeps their face free: the mark goes beside the head.
    const top = at[1] - 13, hidden = talk.who && (cast.faces || []).find(([u, v]) => Math.abs(u - at[0]) < 11 && v - 30 < top + 14 && v - 8 > top)
    const x = at[0] + (hidden ? hidden[0] > at[0] ? -13 : 13 : 0), y = top + (hidden ? 12 : 0) + Math.sin(t * 5) * 1.2
    art.rect(x - 3, y, 6, 13, '#253342')
    // Same colour as the name tag.
    art.rect(x - 2, y + 1, 4, 7, talk.color || '#ffda4a')
    art.rect(x - 2, y + 9, 4, 3, talk.color || '#ffda4a')
  }
}
