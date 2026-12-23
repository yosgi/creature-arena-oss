import { tr } from './i18n.js'
import { battleKey as keyName } from './pad.js'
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
const swapKeys = ['a', 'x', 'y']
const reasonText = {
  insufficient_pokeballs: tr('能量不足'), swap_cooldown: tr('换人冷却'),
  partner_cooldown: tr('伙伴冷却'), signature_cooldown: tr('绝招蓄力中'),
  unit_busy: tr('伙伴正在行动'), owner_not_active: tr('伙伴未上场'),
}
// The arena canvas is a portrait 720x1280 with the field at y 90-968, name plates above and cards
// below. On screens that are not tall enough only the field is shown, as large as possible, and
// cards and rosters become HTML panels. 'side' has cards right and foes left; 'stack', for half a
// screen in couch play, stacks the cards beside the field with partners in a strip below. Portrait
// phones and the shared battle (placed by couch.js) return ''.
export function battleShape(w, h) {
  return w >= h * 1.2 ? 'side' : w >= h * .72 ? 'stack' : ''
}
// Whoever is on the field for each side, opponents first, without yourself (shown above the hand).
export function battleSides(frame) {
  const { units = {}, teams = {}, active = {}, side_teams: camps = {} } = frame.state || {}
  const mine = frame.side, camp = side => camps[side] ?? side
  return Object.keys(teams).filter(side => side !== mine).map(side => {
    const all = teams[side].map(id => units[id]).filter(Boolean)
    const unit = units[active[side]] || all[0]
    return unit && { ally: camp(side) === camp(mine), total: all.length, alive: all.filter(u => u.hp > 0).length,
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
export class SharedHand {
  constructor(send, seat, portraits) {
    this.send = send
    this.seat = seat
    this.portraits = portraits
    this.portraitCache = new Map()
    this.data = null
    this.match = ''
    this.selection = null
    this.page = 0
    this.key = ''
    this.root = document.createElement('section')
    this.root.id = 'sharedControls'
    this.root.hidden = true
    // Do not redraw while a card is pressed. Energy and health change several times a second, and
    // replacing the button between press and release loses the click.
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
  }
  clear() {
    this.match = ''
    this.selection = null
    this.key = ''
    this.data = null
    this.infoKey = ''
    this.held = false
    this.root.remove()
    this.info.remove()
  }
  get cards() {
    return this.data?.cards || []
  }
  update(frame, playable, parent) {
    if (!frame?.controls) return
    if (this.match !== frame.id || this.data?.active !== frame.controls.active) {
      this.selection = null
      this.page = 0
      this.match = frame.id
    }
    this.data = frame.controls
    this.playable = playable
    // When cards run out and this group is gone, really go back, so that drawing cards later does
    // not jump ahead.
    this.page = faceKeys(this.cards, this.page).page
    if (!this.cards.some(card => card.id === this.selection)) this.selection = null
    if (this.root.parentNode !== parent) {
      parent.appendChild(this.root)
      this.key = ''
    }
    this.root.hidden = false
    this.render()
    if (this.info.parentNode !== parent) parent.appendChild(this.info)
    this.renderInfo(frame)
  }
  renderInfo(frame) {
    const sides = battleSides(frame), left = clock(frame.state)
    const key = JSON.stringify([left, sides])
    if (key === this.infoKey) return
    this.infoKey = key
    const el = (tag, cls, value) => {
      const node = document.createElement(tag)
      if (cls) node.className = cls
      if (value !== undefined) node.textContent = value
      return node
    }
    const out = [el('p', 'battle-clock', tr('剩余 {left}', { left }))]
    for (const side of sides) {
      const row = el('div', 'battle-side')
      row.dataset.ally = side.ally
      const words = el('div')
      const mon = { ...side.mon, name: this.portraits.name?.(side.mon.form) || '' }
      words.append(el('small', '', (side.ally ? tr('队友') : tr('对手')) + (side.total > 1 ? tr(' · 还剩 {alive}/{total}', { alive: side.alive, total: side.total }) : '')),
        el('strong', '', mon.name), this.health(mon))
      row.append(this.avatar(mon), words)
      out.push(row)
    }
    this.info.replaceChildren(...out)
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
      entry = {source, ready: this.portraits.paint(source, key)}
      this.portraitCache.set(key, entry)
      if (!entry.ready) {
        this.portraits.load(key).then(() => {
          entry.ready = this.portraits.paint(source, key)
          if (entry.ready && this.data) {
            this.key = ''
            this.render()
          }
        }).catch(() => {})
      }
    }
    if (entry.ready) {
      const context = canvas.getContext('2d')
      context.imageSmoothingEnabled = false
      context.drawImage(entry.source, 0, 0)
    }
    return canvas
  }
  health(mon) {
    const hp = Math.max(0, Math.round(mon.hp))
    const max = Math.max(1, Math.round(mon.maxHp))
    const ratio = Math.min(1, hp / max)
    const box = document.createElement('div')
    box.className = 'shared-health'
    const label = document.createElement('small')
    label.className = 'shared-hp-value'
    label.textContent = hp + '/' + max
    const bar = document.createElement('div')
    bar.className = 'shared-hp-track'
    bar.setAttribute('role', 'progressbar')
    bar.setAttribute('aria-label', tr('{name} 体力', { name: mon.name }))
    bar.setAttribute('aria-valuenow', String(Math.min(hp, max)))
    bar.setAttribute('aria-valuemax', String(max))
    bar.dataset.health = ratio <= .25 ? 'low' : ratio <= .5 ? 'medium' : 'high'
    const fill = document.createElement('i')
    fill.style.width = ratio * 100 + '%'
    bar.append(fill)
    box.append(label, bar)
    return box
  }
  render() {
    if (this.held) return
    const chosen = this.cards.find(card => card.id === this.selection)
    const layout = faceKeys(this.cards, this.page)
    const key = JSON.stringify([keyName('A'), this.selection, layout.page, this.playable, this.data?.energy, this.data?.roster,
      this.cards.map(card => [card.id, card.title, card.cost, card.charge,
        card.targets.map(t => [t.target.unit_id, t.name, t.ok, t.reason])])])
    if (key === this.key) return
    this.key = key
    const text = (tag, value, cls) => {
      const el = document.createElement(tag)
      el.textContent = value
      if (cls) el.className = cls
      return el
    }
    const header = document.createElement('header')
    header.className = 'shared-hand-header'
    header.append(text('strong', this.seat ? tr('{seat}P · 手牌', { seat: this.seat }) : tr('手牌')), text('span',
      tr('◆ 能量 {energy}/{maxEnergy}', { energy: this.data.energy, maxEnergy: this.data.maxEnergy }), 'shared-energy'))
    const roster = document.createElement('div')
    roster.className = 'shared-roster'
    for (const mon of this.data.roster || []) {
      const item = document.createElement('div')
      item.className = 'shared-mon'
      item.dataset.active = mon.active
      item.dataset.fainted = mon.hp <= 0
      item.append(this.avatar(mon), text('strong', mon.name),
        text('small', mon.active ? tr('出战中') : mon.hp <= 0 ? tr('已倒下') : tr('后备')), this.health(mon))
      roster.append(item)
    }
    const list = document.createElement('div')
    list.className = 'shared-cards'
    const button = (card, label, target = null, index = -1) => {
      const el = document.createElement('button')
      el.className = 'shared-card'
      el.dataset.kind = card.kind
      const allowed = target ? target.ok : card.targets.some(t => t.ok)
      el.disabled = !this.playable || !allowed
      el.append(text('span', keyName(label.toUpperCase()), 'shared-key'))
      const mon = target && this.data.roster?.find(member => member.id === target.target.unit_id)
      if (mon) {
        el.classList.add('shared-swap-target')
        el.append(this.avatar(mon), text('strong', mon.name), this.health(mon))
      } else {
        el.append(text('strong', target?.name || card.title))
      }
      if (card.kind === 'signature' && card.charge) {
        const percent = Math.max(0, Math.min(100, card.charge.percent))
        const ready = this.playable && allowed
        el.dataset.ready = ready
        const status = ready ? tr('{key} 可释放', { key: keyName('LB') }) : percent < 100
          ? tr('{percent}% · 预计 {seconds} 秒', { percent, seconds: card.charge.seconds })
          : '100% · ' + (reasonText[card.targets[0]?.reason] || tr('等待行动'))
        el.append(text('small', status, 'shared-charge-status'))
        const track = document.createElement('div')
        track.className = 'shared-charge-track'
        track.setAttribute('role', 'progressbar')
        track.setAttribute('aria-label', tr('{title}蓄力', { title: card.title }))
        track.setAttribute('aria-valuenow', String(percent))
        track.setAttribute('aria-valuemax', '100')
        const fill = document.createElement('i')
        fill.style.width = percent + '%'
        track.append(fill)
        el.append(track)
      } else {
        el.append(text('small', allowed ? tr('{cost} 能量', { cost: card.cost }) : reasonText[(target || card.targets[0])?.reason] || tr('暂不可用')))
      }
      el.onclick = () => this.press(card.id, index)
      return el
    }
    const title = chosen ? text('div', tr('选择换上谁 · {key} 取消', { key: keyName('B') }), 'shared-hand-hint') : null
    if (chosen) {
      chosen.targets.forEach((target, i) => {
        if (i < swapKeys.length) list.append(button(chosen, swapKeys[i], target, i))
      })
      const cancel = text('button', tr('{key} 取消', { key: keyName('B') }), 'shared-cancel')
      cancel.onclick = () => { this.selection = null; this.render() }
      list.append(cancel)
    } else {
      for (const key of ['a', 'b', 'x', 'y']) if (layout.keys[key]) list.append(button(layout.keys[key], key))
      if (layout.pages > 1) {
        const more = text('button', tr('‹ › 换一组 {page}/{pages}', { page: layout.page + 1, pages: layout.pages }), 'shared-cancel')
        more.onclick = () => this.turn(1)
        list.append(more)
      }
      const signature = this.cards.find(card => card.kind === 'signature')
      if (signature) list.append(button(signature, 'LB'))
    }
    this.root.replaceChildren(header, roster, ...(title ? [title] : []), list)
  }
  press(id, index = -1) {
    if (!this.playable) return
    const card = this.cards.find(c => c.id === id)
    if (!card) return
    if (card.kind === 'swap' && index < 0) {
      if (card.targets.some(t => t.ok)) {
        this.selection = id
        this.render()
      }
      return
    }
    const target = index < 0 ? card.targets.find(t => t.ok) : card.targets[index]
    if (!target?.ok) return
    this.selection = null
    this.send('card', {card_id: id, target: target.target})
    this.render()
  }
  turn(step) {
    const {page, pages} = faceKeys(this.cards, this.page)
    if (pages < 2) return
    this.page = (page + step + pages) % pages
    this.render()
  }
  input(press, nav = null) {
    if (!this.playable) return
    if (!this.selection && (nav === 'left' || nav === 'right')) this.turn(nav === 'right' ? 1 : -1)
    if (press.lb) {
      this.selection = null
      const signature = this.cards.find(card => card.kind === 'signature')
      if (signature) this.press(signature.id)
      this.render()
      return
    }
    if (this.selection) {
      if (press.b) {
        this.selection = null
        this.render()
        return
      }
      const index = swapKeys.findIndex(key => press[key])
      if (index >= 0) this.press(this.selection, index)
      return
    }
    const {keys} = faceKeys(this.cards, this.page)
    const card = keys[['a', 'b', 'x', 'y'].find(key => press[key] && keys[key])]
    if (card) this.press(card.id)
  }
}
