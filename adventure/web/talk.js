import { COUCH_KEYS } from './pad.js'
import { dress, hop } from './speakers.js'
import { reveal, dim } from './reveal.js'
import { pledgeChoices, paintPledges } from './pledge.js'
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

// What the other player does when one picks cmd: 'same' picks it too, 'close' closes (settled for
// both), '' keeps choosing. Only choices about both players count: spending, own battles and own
// creatures are never decided for someone else.
const TOGETHER = {
  dismiss: 'same', continue: 'same', more: 'same', coop: 'close',
  lift: 'same', give_photo: 'same',
  'bay:later': 'same', 'bay_farewell:join': 'close', 'bay_farewell:later': 'same', 'bay:join': 'close', 'bay_homecoming:join': 'close', 'bay_homecoming:later': 'same', 'bay_carp:join': 'close', 'bay_carp:feed': 'close',
  'valley_memory:truth': 'same', 'valley_dawn:join': 'close', 'valley_dawn:later': 'same',
  'tide_quest:accept': 'close', 'tide_quest:later': 'same', 'lamplight:meet_dragon': 'close',
  // Misty Pines: the way to take, tracks and the Hazefox concern both.
  'fog_bridge:straight': 'close', 'fog_bridge:detour': 'close', 'fog_lead:straight': 'close', 'fog_lead:detour': 'close',
  'fog_print0:follow': 'close', 'fog_print1:follow': 'close',
  'dragon_photo:shoot': 'same', 'lamplight:photo': 'same', 'lamplight:pet': 'close',
}
export const partnerMove = (id, cmd) => TOGETHER[id + ':' + cmd] || TOGETHER[cmd] || ''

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
  let joint = null
  requestAnimationFrame(function draw() {
    const from = joint && !box.hidden && seats()[0]?.pledgeState?.()
    if (from) paintPledges(box, joint, from.pledges, from.age, from.names)
    requestAnimationFrame(draw)
  })
  return {
    hide() {
      joint = null
      if (!box.hidden) box.hidden = true
      drawn = spoke = told = ''
    },
    show(a, b) {
      const at = Math.min(a.stage, a.rows.length - 1), [who, ...text] = a.rows[at].split('\n')
      const key = JSON.stringify([a.id, at, who, text, a.choices, a.cmds, a.focus, b.focus, a.pad, b.pad, a.onBack, b.onBack, a.mirror, b.mirror, !!a.joint && !!b.joint, !!a.face, a.speaker])
      if (key === drawn) return
      drawn = key
      const by = a.speaker || { kind: 'person', name: who, color: '' }
      dress(box, box.firstChild, name, by, by.mark, spoke !== by.kind + by.name)
      spoke = by.kind + by.name
      const words = a.id + at + text
      if (words !== told) dim(box, reveal(line, text.join('\n')))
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
      joint = a.joint && b.joint ? { ...a.joint, here: true } : null
      box.classList.toggle('deciding', !!joint)
      if (joint) {
        const both = k => [...new Set([a.keys[k], b.keys[k]])].join(' / '), first = () => seats()[0]
        const labels = Object.fromEntries(a.buttons)
        pledgeChoices(foot, joint, labels, first()?.pledgeState().names || ['1P', '2P'], { a: both('a'), b: both('b'), x: both('x'), y: both('y') }, {
          press: cmd => first()?.holdChoice(cmd), leave: () => first()?.jointKeys({ x: true }),
          rest: a.buttons.filter(([cmd]) => !joint.cmds.includes(cmd)).slice(0, 1), pick: () => first()?.jointKeys({ y: true }),
        })
        box.hidden = false
        return
      }
      const hint = document.createElement('span')
      // "Back" has no command: you only leave, so it does not count as a separate choice.
      const real = a.cmds.filter(Boolean)
      hint.textContent = !(a.mirror || b.mirror) && real.some(cmd => !partnerMove(a.id, cmd)) ? tr('各自选择') : real.length > 1 ? tr('谁选都算两个人的') : tr('谁按确认都行')
      foot.append(hint)
      // The confirm key is shown at each player's cursor, or on the button when there is only
      // "continue"; the back key on "back". Seats using the keyboard get their keyboard key.
      const both = k => [...new Set([a.pad ? k : COUCH_KEYS[1][k], b.pad ? k : COUCH_KEYS[2][k]])].join(' / ')
      const on = test => [[1, a.pad], [2, b.pad]].filter(([s]) => test(s === 1 ? a : b))
      if (a.choices.length) a.choices.forEach((label, i) => button(label, i, i === 0, a.choices.length > 1 ? on(x => x.focus === i) : [], i === a.back ? both('B') : '', i === a.back))
      else button(tr('继续　›'), -1, true, [], both('A'))
      if (a.back < 0) button(tr('返回'), -2, false, a.choices.length ? on(x => x.onBack) : [], both('B'))
      box.hidden = false
    },
  }
}

// ---- Who is speaking ----
// People whose name differs from their spot: where they are drawn and with which look (landmarks in
// life.js). Everyone else is found by the spot's name.
const CAST = {
  阿响: ['ranch_fraud', 8], 小芒: ['ranch_fraud', 9], 路过的旅人: ['ranch_fraud', 9], 黑衣人: ['lake_net', 14],
  木伯: ['north_soup', 6], 暖婆婆: ['north_soup', 13], // those around the soup table
  栖婆婆: ['fog_granny', 9], 海音: ['tide', 6], 铃野: ['wind', 9], 阿穗: ['maple', 7], 阿麦: ['maple', 11],
}
const HERDER = ['阿牧', '@12'] // i18n: skip, the herder following a player (trip.escorts)

// Draw people at story spots as usual while noting where, so new or moved people need no change
// here. Whoever starts speaking hops twice: last frame's position (lastAt) tells who it is, and the
// noted height excludes the hop.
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
    // Modules that draw people themselves (valley.js) report the name.
    cast: { value: (name, x, y, top) => { seen.push({ name, x, y, top }) } },
    hero: { value: (look, x, y, ...rest) => { seen.push({ look, x, y, top: y - 30 }); return art.hero(look, x, y - lift(talks, x, y - 30), ...rest) } },
    figure: { value: (look, x, y) => { seen.push({ look, x, y, top: y - 32 }) } }, // people drawn without sprites (fog_art.js)
    sprite: { value: (key, x, y, face, anim, scale = 1, ...rest) => {
      const size = art.imgs[key + anim]?.bounds
      const top = y - (size ? size.height * scale + 3 : 30)
      seen.push({ x, y, top })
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

// A small mark above whoever speaks, only one when both players listen to the same person.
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
    // Same colour as the name tag.
    art.rect(x - 2, y + 1, 4, 7, talk.color || '#ffda4a')
    art.rect(x - 2, y + 9, 4, 3, talk.color || '#ffda4a')
  }
}
