import { tr } from './i18n.js'
import { battleKey as keyName, fingers } from './pad.js'
// Both local seats use the same authoritative card ids and legal targets. The renderer draws only
// the battlefield; hands, rosters and foes are HTML beside it. Keys follow the same rule as the
// arena's own controller interface (scripts/ui/pad_battle_hud.gd): they belong to the kind of card,
// not its position. A swaps, B shields, the others take X and Y from left to right, with left /
// right for the next group. Without a swap or shield card, A or B is unused.
const fixed = {swap: 'a', shield: 'b'}
const free = ['x', 'y']
export function faceKeys(cards, page = 0) {
  const keys = {}, rest = []
  for (const card of cards) {
    const key = fixed[card.kind]
    if (card.kind === 'signature') continue
    if (key && !keys[key]) keys[key] = card
    else rest.push(card)
  }
  const pages = Math.max(1, Math.ceil(rest.length / free.length))
  page = Math.max(0, Math.min(page, pages - 1))
  free.forEach((key, i) => {
    const card = rest[page * free.length + i]
    if (card) keys[key] = card
  })
  return {keys, pages, page}
}
const SETTLE = 200, AGAIN = 1500 // ms
// Tells the referee whom the player wants next, in case the active one faints. Only what the player chose, quick
// choices once, and again when the word was lost with the connection. The hand and the arena of a phone share it.
export class NextUp {
  constructor(send) {
    this.send = send
    this.match = ''
    this.unit = ''
    this.n = 0
    this.at = 0
  }
  // With every state of the battle: what the referee knows.
  read(frame, now = performance.now()) {
    const { unit = '', n = 0 } = frame.controls?.next || {}
    if (this.match !== frame.id) {
      // A new battle, or this page was loaded again in the middle of one.
      clearTimeout(this.wait)
      this.match = frame.id
      this.unit = unit
      this.n = n
      this.at = now
    }
    this.n = Math.max(this.n, n)
    if (this.unit && this.unit !== unit && now - this.at > AGAIN) this.tell(now)
  }
  say(unit) {
    this.unit = unit
    this.at = performance.now()
    clearTimeout(this.wait)
    if (unit) this.wait = setTimeout(() => this.tell(), SETTLE)
  }
  tell(now = performance.now()) {
    clearTimeout(this.wait)
    this.at = now
    this.send('next', { fight: this.match, unit: this.unit, n: ++this.n })
  }
}
// What the foe of a lit card is about to do (game/timing.js).
export const threat = ({ foe, ultimate, card }) => card === 'swap' ? tr('{foe}的大范围绝招，快换人', { foe }) : ultimate ? tr('{foe}要放绝招了', { foe }) : tr('{foe}的强力攻击要来了', { foe })
const reasonText = {
  insufficient_pokeballs: tr('能量不足'), swap_cooldown: tr('换人冷却'),
  partner_cooldown: tr('伙伴冷却'), signature_cooldown: tr('绝招蓄力中'),
  unit_busy: tr('伙伴正在行动'), owner_not_active: tr('伙伴未上场'),
  partner_active: tr('伙伴在场上'), no_bench: tr('没有后备'), fainted: tr('已倒下'), swap_in_progress: tr('正在换人'),
}
// How full each of `count` energy balls is. A ball that is almost charged stops visibly below the
// rim, so that only a really full one looks full.
export function orbLevels(energy, progress, count) {
  return Array.from({ length: count }, (_, i) =>
    (i < energy ? 1 : i === energy ? Math.round(Math.min(.9, Math.max(0, progress || 0) * .9) * 1000) / 1000 : 0))
}
// Whether a card can be played, only waits for energy, or is blocked by something else. The rules
// check the energy last, so that reason means nothing else is in the way.
export function cardState(targets, playable = true) {
  if (targets.some(t => t.ok)) return playable ? 'ready' : 'wait'
  return targets.some(t => t.reason === 'insufficient_pokeballs') ? 'charging' : 'blocked'
}
// {side: {name, mark}} for one page. A person keeps one mark on every screen of a couch: 1 for the
// first seat, 2 for the second. On separate screens 1 is the viewer. 0 are people of the story.
export function trainerMarks(trainers, me, seat) {
  return Object.fromEntries(Object.entries(trainers || {}).map(([side, t]) => [side, {
    name: t.name, mark: t.player == null ? 0 : t.player === me ? seat || 1 : seat ? 3 - seat : 2 }]))
}
// The arena canvas is a portrait 720x1280 with the field at y 90-968, name plates above and cards
// below. On screens that are not tall enough only the field is shown, as large as possible, and
// cards and rosters become HTML panels. 'side' has cards right and foes left; 'stack', for half a
// screen in couch play, stacks the cards beside the field with partners in a strip below. Portrait
// phones and the shared battle (placed by couch.js) return ''.
export function battleShape(w, h) {
  return w >= h * 1.2 ? 'side' : w >= h * .72 ? 'stack' : ''
}
function timedRim() {
  const rim = document.createElementNS('http://www.w3.org/2000/svg', 'svg')
  rim.setAttribute('class', 'timed-rim')
  rim.setAttribute('aria-hidden', 'true')
  rim.innerHTML = '<rect pathLength="1"/><rect class="run" pathLength="1"/>'
  return rim
}
// Whoever is on the field for each side, opponents first, without yourself (shown above the hand).
export function battleSides(frame) {
  const { units = {}, teams = {}, active = {}, side_teams: camps = {} } = frame.state || {}
  const mine = frame.side, camp = side => camps[side] ?? side
  return Object.keys(teams).filter(side => side !== mine).map(side => {
    const all = teams[side].map(id => units[id]).filter(Boolean)
    const unit = units[active[side]] || all[0]
    return unit && { side, ally: camp(side) === camp(mine), total: all.length, alive: all.filter(u => u.hp > 0).length,
      mon: { form: unit.form, hp: unit.hp, maxHp: unit.max_hp } }
  }).filter(Boolean).sort((a, b) => a.ally - b.ally)
}
// Time left: a match lasts at most 480 s (match_time_limit in data/battle_config.json, checked by
// test_shared_hand.py).
export const MATCH_SECONDS = 480
export function clock(state) {
  const left = Math.max(0, Math.ceil(MATCH_SECONDS - (state?.elapsed || 0)))
  return Math.floor(left / 60) + ':' + String(left % 60).padStart(2, '0')
}
const make = (tag, cls = '', text = '') => {
  const node = document.createElement(tag)
  if (cls) node.className = cls
  if (text !== '') node.textContent = text
  return node
}
// Writes a text only when it changed; true if it did.
const put = (node, text) => {
  if (node.textContent === text) return false
  node.textContent = text
  return true
}
// Triangle, diamond or cross: the marks of the arena (scripts/view/name_tags.gd).
const seatMark = mark => {
  const node = make('i', 'seat-mark')
  node.dataset.mark = mark
  node.setAttribute('aria-hidden', 'true')
  return node
}
const copy = (source, canvas) => {
  const context = canvas.getContext('2d')
  context.imageSmoothingEnabled = false
  context.drawImage(source, 0, 0)
}
export class SharedHand {
  constructor(send, seat, portraits) {
    this.send = send
    this.seat = seat
    this.portraits = portraits
    this.portraitCache = new Map()
    this.data = null
    this.match = ''
    this.framed = '' // the reserve that comes in next
    this.chosen = false // whether the player has picked one: then nobody else changes it
    this.next = new NextUp(send)
    this.pressedFor = '' // whose ultimate the player pressed last
    this.page = 0
    this.key = ''
    this.root = document.createElement('section')
    this.root.id = 'sharedControls'
    this.root.hidden = true
    // Do not rebuild while a card is pressed: replacing the button between press and release loses
    // the click. Energy and health are written into the existing elements.
    this.held = false
    this.root.onpointerdown = e => {
      if (e.button) return
      this.held = true
      const end = () => {
        removeEventListener('pointerup', end, true)
        removeEventListener('pointercancel', end, true)
        // A context menu or a lost focus may swallow the release.
        removeEventListener('contextmenu', end, true)
        removeEventListener('blur', end)
        // The click follows the release; catch up on the skipped redraw after it.
        setTimeout(() => {
          this.held = false
          if (this.data) this.render()
        }, 0)
      }
      addEventListener('pointerup', end, true)
      addEventListener('pointercancel', end, true)
      addEventListener('contextmenu', end, true)
      addEventListener('blur', end)
    }
    // Left column in enlarged solo battles: active opponents, allies and time left. CSS hides it in
    // merged and half-screen views.
    this.info = document.createElement('section')
    this.info.id = 'battleInfo'
    this.infoKey = ''
    this.trainer = null
    this.live = []
    // The rim of the lit card fills until the moment; the words above the hand say what is coming.
    this.lit = null
    this.rim = null
    this.word = make('p', 'timed-word')
    this.word.setAttribute('role', 'status')
  }
  clear() {
    this.match = ''
    this.framed = ''
    this.chosen = false
    this.key = ''
    this.data = null
    this.infoKey = ''
    this.held = false
    this.live = []
    this.light(null)
    this.root.remove()
    this.info.remove()
  }
  get cards() {
    return this.data?.cards || []
  }
  update(frame, playable, parent) {
    if (!frame?.controls) return
    this.next.read(frame)
    if (this.match !== frame.id) {
      // A new battle, a page loaded again in the middle of one, or a phone turned on its side.
      this.framed = this.next.unit
      this.chosen = !!this.framed
      this.page = 0
      this.match = frame.id
    } else if (this.data?.active !== frame.controls.active) this.page = 0
    this.data = frame.controls
    this.follow()
    this.trainer = frame.trainers?.[frame.side] || null
    this.playable = playable
    // When cards run out and this group is gone, really go back, so that drawing cards later does
    // not jump ahead.
    this.page = faceKeys(this.cards, this.page).page
    if (this.root.parentNode !== parent) {
      parent.appendChild(this.root)
      this.key = ''
    }
    this.root.hidden = false
    this.render()
    for (const event of frame.events || []) if (event.type === 'card_rejected' && event.side === frame.side && event.reason === 'target_fainted') this.refuse(event.card_id)
    if (this.info.parentNode !== parent) parent.appendChild(this.info)
    this.renderInfo(frame)
  }
  // Who can be framed, in the order of the team: fainted ones and a partner that is out on the field cannot.
  get reserves() {
    const can = (this.cards.find(card => card.kind === 'swap')?.targets || []).map(t => t.target.unit_id)
    return (this.data?.roster || []).map(mon => mon.id).filter(id => can.includes(id))
  }
  // Keeps the frame on somebody who can come in. It only moves when the framed one has fainted or is out, to
  // the next in the team, which is also whom the rules would send.
  follow() {
    const able = this.reserves, team = (this.data.roster || []).map(mon => mon.id)
    if (able.includes(this.framed)) return
    const from = team.indexOf(this.framed || this.data.active)
    const next = team.map((_, i) => team[(from + 1 + i) % team.length]).find(id => able.includes(id)) || ''
    if (next === this.framed) return
    this.framed = next
    if (this.chosen) this.next.say(next)
  }
  // The player frames a reserve: with left and right, or by touching its picture.
  choose(id) {
    if (!this.reserves.includes(id) || id === this.framed && this.chosen) return
    this.framed = id
    this.chosen = true
    this.portraits.tick?.()
    this.next.say(id)
    this.render()
  }
  step(by) {
    const able = this.reserves
    if (able.length > 1) this.choose(able[(able.indexOf(this.framed) + by + able.length) % able.length])
  }
  renderInfo(frame) {
    const sides = battleSides(frame), left = clock(frame.state)
    const key = JSON.stringify(sides.map(s => [s.side, s.ally, s.total, s.mon.form, frame.trainers?.[s.side]]))
    if (key !== this.infoKey) {
      this.infoKey = key
      this.infoRows = sides.map(side => {
        const row = make('div', 'battle-side'), words = make('div'), count = make('small')
        row.dataset.ally = side.ally
        const trainer = frame.trainers?.[side.side]
        const mon = { ...side.mon, name: this.portraits.name?.(side.mon.form) || '' }
        row.dataset.mark = trainer?.mark ?? (side.ally ? 2 : 0)
        const owner = make('span', 'battle-owner', trainer?.name || (side.ally ? tr('队友') : tr('对手')))
        const who = make('div', 'battle-who')
        who.append(seatMark(trainer?.mark ?? (side.ally ? 2 : 0)), owner, count)
        const health = this.health(mon)
        words.append(who, make('strong', '', mon.name), health.box)
        row.append(this.avatar(mon), words)
        return { row, count, health }
      })
      this.infoClock = make('p', 'battle-clock')
      this.info.replaceChildren(this.infoClock, ...this.infoRows.map(r => r.row))
    }
    put(this.infoClock, tr('剩余 {left}', { left }))
    sides.forEach((side, i) => {
      put(this.infoRows[i].count, side.total > 1 ? side.alive + '/' + side.total : '')
      this.infoRows[i].health.set(side.mon)
    })
  }
  avatar(mon) {
    const canvas = document.createElement('canvas')
    canvas.className = 'shared-avatar'
    canvas.width = canvas.height = 48
    canvas.setAttribute('aria-hidden', 'true')
    if (!mon?.form) return canvas
    const key = mon.form
    let entry = this.portraitCache.get(key)
    if (!entry) {
      const source = document.createElement('canvas')
      source.width = source.height = 48
      entry = { source, ready: this.portraits.paint(source, key), waiting: [] }
      this.portraitCache.set(key, entry)
      // A creature that comes in during the battle may still be on its way: every square that waits
      // for it is filled when it is there. After a failure the next square asks again.
      if (!entry.ready) {
        const failed = () => { if (this.portraitCache.get(key) === entry) this.portraitCache.delete(key) }
        this.portraits.load(key).then(() => {
          entry.ready = this.portraits.paint(source, key)
          if (!entry.ready) return failed()
          for (const one of entry.waiting.splice(0)) copy(source, one)
        }).catch(failed)
      }
    }
    if (entry.ready) copy(entry.source, canvas)
    else entry.waiting.push(canvas)
    return canvas
  }
  health({ name }) {
    const box = make('div', 'shared-health'), label = make('small', 'shared-hp-value')
    const bar = make('div', 'shared-hp-track'), fill = make('i')
    bar.setAttribute('role', 'progressbar')
    bar.setAttribute('aria-label', tr('{name} 体力', { name }))
    bar.append(fill)
    box.append(label, bar)
    let shown = ''
    return { box, set: mon => {
      const hp = Math.max(0, Math.round(mon.hp)), max = Math.max(1, Math.round(mon.maxHp))
      if (shown === (shown = hp + '/' + max)) return
      const ratio = Math.min(1, hp / max)
      label.textContent = shown
      bar.setAttribute('aria-valuenow', String(Math.min(hp, max)))
      bar.setAttribute('aria-valuemax', String(max))
      bar.dataset.health = ratio <= .25 ? 'low' : ratio <= .5 ? 'medium' : 'high'
      fill.style.width = ratio * 100 + '%'
    } }
  }
  // Energy balls: grey while empty, slowly filling, bright with a small pop once full.
  orbs(count) {
    const box = make('span', 'energy-orbs'), shown = []
    box.setAttribute('aria-hidden', 'true')
    const balls = Array.from({ length: count }, () => {
      const ball = make('i', 'energy-orb'), fill = make('b')
      ball.append(fill)
      box.append(ball)
      return { ball, fill }
    })
    return { box, set: () => orbLevels(this.data.energy, this.data.progress, count).forEach((level, i) => {
      if (shown[i] === level) return
      const { ball, fill } = balls[i]
      // The surface follows a little behind the real value. It drops at once when energy is spent.
      fill.style.transition = level < shown[i] ? 'none' : ''
      fill.style.transform = 'translateY(' + (100 - level * 100) + '%)'
      ball.dataset.full = level === 1
      // Only a ball that fills up while it is on screen pops.
      if (level === 1 && shown[i] !== undefined) ball.dataset.pop = '1'
      else if (level < 1) delete ball.dataset.pop
      shown[i] = level
    }) }
  }
  // Builds the hand when its cards or partners change. Numbers that change all the time (energy,
  // health, charge) are written into the existing elements by the functions in this.live.
  render() {
    const layout = faceKeys(this.cards, this.page)
    const key = JSON.stringify([keyName('A'), fingers(), this.framed, this.reserves, layout.page, this.trainer, this.data.maxEnergy,
      (this.data.roster || []).map(mon => [mon.id, mon.name, mon.form]),
      this.cards.map(card => [card.id, card.title, card.cost, !!card.charge, card.targets.map(t => [t.target.unit_id, t.name])])])
    if (key !== this.key && !this.held) {
      this.key = key
      this.build(layout)
    }
    for (const write of this.live) write()
    this.shine()
  }
  // The card came too late for the creature it was meant for, or too early (press): it shakes its head, and nothing was spent.
  refuse(id) {
    const card = this.cards.find(c => c.id === id), el = card && this.root.querySelector('.shared-card[data-kind="' + card.kind + '"]')
    if (!el) return
    el.classList.remove('refused')
    void el.offsetWidth
    el.classList.add('refused')
  }
  // The card to light (timing.lit()), or null. Asked with every state of the battle.
  light(lit) {
    if (lit && this.lit && lit.prompt === this.lit.prompt && lit.moment === this.lit.moment) return
    const fresh = lit && lit.prompt !== this.lit?.prompt
    this.lit = lit && { ...lit }
    clearTimeout(this.dark)
    // No state may come for a while: the light goes out by itself.
    if (lit) this.dark = setTimeout(() => this.light(null), Math.max(0, lit.moment + lit.good - performance.now() / 1000) * 1000)
    if (!lit || fresh) this.run = null
    this.shine()
    if (fresh) this.say()
  }
  shine() {
    const lit = this.lit, el = lit && this.root.isConnected && !this.root.hidden ? this.root.querySelector('.shared-card[data-kind="' + lit.card + '"]') : null
    if (el !== this.litCard) {
      this.litCard?.classList.remove('lit')
      el?.classList.add('lit')
      this.litCard = el
      this.run = null
      if (el) el.append(this.rim ||= timedRim())
      else this.rim?.remove()
    }
    document.body.toggleAttribute('data-timed', !!el)
    if (!el) return this.word.remove()
    if (this.run === lit.moment) return
    // The rim runs on the browser's own clock; a moment that moves only changes how much is left.
    this.run = lit.moment
    const now = performance.now() / 1000, whole = Math.max(.1, lit.moment - lit.from), done = Math.max(0, now - lit.from) / whole
    this.anim?.cancel()
    this.anim = this.rim.lastChild.animate([{ strokeDashoffset: 1 - done }, { strokeDashoffset: 0 }], { duration: Math.max(50, (lit.moment - now) * 1000), fill: 'forwards' })
    el.classList.remove('hot')
    clearTimeout(this.heat)
    this.heat = setTimeout(() => el.classList.add('hot'), Math.max(0, lit.moment - .16 - now) * 1000)
  }
  // Above the hand, or beside it where the cards stand in a column.
  say() {
    const lit = this.lit, ui = this.root.parentNode
    if (!lit || !this.litCard || !ui) return
    this.word.replaceChildren(make('strong', '', threat(lit)))
    if (lit.first) this.word.append(make('span', '', fingers() ? tr('牌边走满一圈时点这张牌') : tr('牌边走满一圈时按 {key}', { key: keyName(lit.card === 'shield' ? 'B' : 'A') })))
    const area = ui.getBoundingClientRect(), hand = this.root.getBoundingClientRect(), column = document.body.dataset.battle === 'stack'
    const cards = this.litCard.parentNode.getBoundingClientRect()
    this.word.style.right = area.right - (column ? cards.left - 8 : hand.right) + 'px'
    this.word.style.left = column ? '' : hand.left - area.left + 'px'
    this.word.style.top = column ? cards.top - area.top + 'px' : Math.max(4, hand.top - area.top - 8) + 'px'
    this.word.dataset.at = column ? 'beside' : hand.top - area.top > 90 ? 'above' : 'over'
    ui.append(this.word)
  }
  build(layout) {
    const live = this.live = []
    const header = make('header', 'shared-hand-header'), name = make('strong')
    const mark = this.trainer?.mark ?? (this.seat || 1)
    name.append(seatMark(mark), make('span', '', this.trainer?.name || (this.seat ? this.seat + 'P' : tr('手牌'))))
    const energy = make('span', 'shared-energy'), amount = make('span'), pool = this.orbs(this.data.maxEnergy)
    energy.append(pool.box, amount)
    header.append(name, energy)
    live.push(pool.set, () => {
      const count = this.data.energy + '/' + this.data.maxEnergy
      if (put(amount, count)) energy.setAttribute('aria-label', tr('能量 {count}', { count }))
    })
    const memberOf = id => this.data.roster?.find(member => member.id === id)
    const roster = make('div', 'shared-roster')
    for (const { id } of this.data.roster || []) {
      const item = make('div', 'shared-mon'), role = make('small'), first = memberOf(id), health = this.health(first)
      item.append(this.avatar(first), make('strong', '', first.name), role, health.box)
      item.dataset.id = id
      if (this.reserves.includes(id)) {
        item.dataset.framed = id === this.framed
        item.dataset.more = this.reserves.length > 1
        item.setAttribute('role', 'button')
        item.setAttribute('aria-pressed', String(id === this.framed))
        item.onclick = () => this.choose(id)
      }
      roster.append(item)
      live.push(() => {
        const mon = memberOf(id)
        if (!mon) return
        health.set(mon)
        if (put(role, mon.active ? tr('出战中') : mon.hp <= 0 ? tr('已倒下') : tr('后备'))) {
          item.dataset.active = mon.active
          item.dataset.fainted = mon.hp <= 0
        }
      })
    }
    const list = make('div', 'shared-cards')
    const button = (first, label) => {
      const el = make('button', 'shared-card')
      el.dataset.kind = first.kind
      el.append(make('span', 'shared-key', keyName(label.toUpperCase())))
      const cardNow = () => this.cards.find(card => card.id === first.id) || first
      const targetsNow = () => this.targets(cardNow())
      // The card of a switch always shows who comes in.
      const mon = first.kind === 'swap' && memberOf(this.framed)
      if (mon) {
        el.classList.add('shared-swap-target')
        el.append(this.avatar(mon), make('strong', '', tr('换上{name}', { name: mon.name })))
      } else {
        // What the card does comes first; whom it is for is the smaller word.
        const icon = make('span', 'shared-icon')
        icon.setAttribute('aria-hidden', 'true')
        if (first.kind === 'shield' || first.kind === 'partner') el.append(icon)
        el.append(make('strong', '', first.title))
        if (first.kind !== 'swap' && first.kind !== 'signature' && first.targets[0]?.name) el.append(make('span', 'shared-for', first.targets[0].name))
      }
      if (first.kind === 'signature' && first.charge) this.chargeRow(el, cardNow)
      else {
        const row = make('span', 'shared-cost'), orbs = this.orbs(first.cost), note = make('small')
        if (first.cost) row.append(orbs.box)
        row.append(note)
        el.append(row)
        live.push(orbs.set, () => {
          const targets = targetsNow(), state = cardState(targets, this.playable)
          el.dataset.state = state
          // "1/2" while energy is all that is missing, otherwise what is in the way.
          put(note, state === 'blocked' ? reasonText[targets[0]?.reason] || (targets.length ? tr('暂不可用') : tr('没有后备'))
            : Math.min(first.cost, this.data.energy) + '/' + first.cost)
        })
      }
      live.push(() => {
        const off = !this.playable || !(targetsNow().some(t => t.ok) || first.kind === 'signature' && this.data.tandem?.on)
        if (el.disabled !== off) el.disabled = off
      })
      el.onclick = () => this.press(first.id)
      return el
    }
    for (const key of ['a', 'b', 'x', 'y']) if (layout.keys[key]) list.append(button(layout.keys[key], key))
    if (layout.pages > 1) {
      const more = make('button', 'shared-cancel', tr('‹ › 换一组 {page}/{pages}', { page: layout.page + 1, pages: layout.pages }))
      more.onclick = () => this.turn(1)
      list.append(more)
    }
    const signature = this.cards.find(card => card.kind === 'signature')
    if (signature) list.append(button(signature, 'LB'))
    this.root.replaceChildren(header, roster, list)
  }
  // Charge of the ultimate: percentage, expected time and bar.
  chargeRow(el, cardNow) {
    const status = make('small', 'shared-charge-status'), track = make('div', 'shared-charge-track'), fill = make('i')
    track.setAttribute('role', 'progressbar')
    track.setAttribute('aria-label', tr('{title}蓄力', { title: cardNow().title }))
    track.setAttribute('aria-valuemax', '100')
    track.append(fill)
    el.append(status, track)
    this.live.push(() => {
      const card = cardNow(), { on = false, first = '', left = 0, busy = false } = this.data.tandem || {}
      // One thing at a time: while a card is lit against an attack (busy) this one asks for nothing. A press still counts.
      const asked = !on || !this.playable || busy && first !== 'me' ? '' : first || 'both', waits = asked === 'me' || asked === 'friend'
      // While somebody waits the bar shows how long still.
      const percent = waits ? Math.round(Math.min(1, left / .9) * 100) : Math.max(0, Math.min(100, card.charge?.percent || 0))
      const ready = this.playable && card.targets.some(t => t.ok)
      if ((el.dataset.tandem || '') !== asked) el.dataset.tandem = asked
      const key = keyName('LB')
      put(status, asked === 'both' ? fingers() ? tr('两边一起点，一起放！') : tr('两边一起按，一起放！你按 {key}', { key }) : asked === 'me' ? tr('等队友一起…')
        : asked === 'friend' ? fingers() ? tr('队友在等你，快点这里！') : tr('队友在等你，快按 {key}！', { key }) : ready ? fingers() ? tr('可释放') : tr('{key} 可释放', { key: keyName('LB') }) : percent < 100
        ? tr('{percent}% · 预计 {seconds} 秒', { percent, seconds: card.charge?.seconds || 0 })
        : '100% · ' + (reasonText[card.targets[0]?.reason] || tr('等待行动')))
      if (el.dataset.ready !== String(ready)) el.dataset.ready = ready
      if (fill.style.width === percent + '%') return
      fill.style.width = percent + '%'
      track.setAttribute('aria-valuenow', String(percent))
    })
  }
  targets(card) {
    return card.kind === 'swap' ? card.targets.filter(t => t.target.unit_id === this.framed) : card.targets
  }
  // Both ultimates at once: offered, and this player has not pressed yet for the partner on the field; whoever came in
  // after the first press can be pressed for as well. Then even one that is not charged can go.
  get together() {
    return !!this.data?.tandem?.on && (this.data.tandem.first !== 'me' || this.pressedFor !== this.data.active)
  }
  press(id) {
    if (!this.playable) return
    const card = this.cards.find(c => c.id === id)
    if (card?.kind === 'signature' && this.data.tandem?.on && !this.together) return
    const target = card && this.targets(card).find(t => t.ok || card.kind === 'signature' && this.together)
    // Two who try their ultimates together before either is charged see that they were heard, and that it is too early.
    if (!target) return card?.kind === 'signature' && this.data.tandem?.pair && this.refuse(id)
    if (card.kind === 'signature') this.pressedFor = this.data.active
    this.send('card', {card_id: id, target: target.target}, card.kind)
    this.render()
  }
  turn(step) {
    const {page, pages} = faceKeys(this.cards, this.page)
    if (pages < 2) return
    this.page = (page + step + pages) % pages
    this.render()
  }
  // Left and right always choose who comes in; no hand of the adventure has more cards than keys.
  input(press, nav = null) {
    if (nav === 'left' || nav === 'right') this.step(nav === 'right' ? 1 : -1)
    if (!this.playable) return
    if (press.lb) {
      const signature = this.cards.find(card => card.kind === 'signature')
      if (signature) this.press(signature.id)
      return
    }
    const {keys} = faceKeys(this.cards, this.page)
    const card = keys[['a', 'b', 'x', 'y'].find(key => press[key] && keys[key])]
    if (card) this.press(card.id)
  }
}
