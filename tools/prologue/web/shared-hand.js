// Both local seats use the same authoritative card IDs and legal targets.
// The renderer is used only for the central shared battlefield.
const face = ['a', 'b', 'x', 'y']
const swapKeys = ['a', 'x', 'y']
const reasonText = {
  insufficient_pokeballs: '能量不足', swap_cooldown: '换人冷却',
  partner_cooldown: '伙伴冷却', signature_cooldown: '绝招蓄力中',
  unit_busy: '伙伴正在行动', owner_not_active: '伙伴未上场',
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
    this.key = ''
    this.root = document.createElement('section')
    this.root.id = 'sharedControls'
    this.root.hidden = true
  }
  clear() {
    this.match = ''
    this.selection = null
    this.key = ''
    this.data = null
    this.root.remove()
  }
  get cards() {
    return this.data?.cards || []
  }
  update(frame, playable, parent) {
    if (!frame?.controls) return
    if (this.match !== frame.id || this.data?.active !== frame.controls.active) {
      this.selection = null
      this.match = frame.id
    }
    this.data = frame.controls
    this.playable = playable
    if (!this.cards.some(card => card.id === this.selection)) this.selection = null
    if (this.root.parentNode !== parent) {
      parent.appendChild(this.root)
      this.key = ''
    }
    this.root.hidden = false
    this.render()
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
    bar.setAttribute('aria-label', mon.name + ' 体力')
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
    const chosen = this.cards.find(card => card.id === this.selection)
    const normal = this.cards.filter(card => card.kind !== 'signature')
    const key = JSON.stringify([this.selection, this.playable, this.data?.energy, this.data?.roster,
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
    header.append(text('strong', this.seat + 'P · 手牌'), text('span',
      '◆ 能量 ' + this.data.energy + '/' + this.data.maxEnergy, 'shared-energy'))
    const roster = document.createElement('div')
    roster.className = 'shared-roster'
    for (const mon of this.data.roster || []) {
      const item = document.createElement('div')
      item.className = 'shared-mon'
      item.dataset.active = mon.active
      item.dataset.fainted = mon.hp <= 0
      item.append(this.avatar(mon), text('strong', mon.name),
        text('small', mon.active ? '出战中' : mon.hp <= 0 ? '已倒下' : '后备'), this.health(mon))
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
      el.append(text('span', label.toUpperCase(), 'shared-key'))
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
        const status = ready ? 'LB 可释放' : percent < 100
          ? percent + '% · 预计 ' + card.charge.seconds + ' 秒'
          : '100% · ' + (reasonText[card.targets[0]?.reason] || '等待行动')
        el.append(text('small', status, 'shared-charge-status'))
        const track = document.createElement('div')
        track.className = 'shared-charge-track'
        track.setAttribute('role', 'progressbar')
        track.setAttribute('aria-label', card.title + '蓄力')
        track.setAttribute('aria-valuenow', String(percent))
        track.setAttribute('aria-valuemax', '100')
        const fill = document.createElement('i')
        fill.style.width = percent + '%'
        track.append(fill)
        el.append(track)
      } else {
        el.append(text('small', allowed ? card.cost + ' 能量' : reasonText[(target || card.targets[0])?.reason] || '暂不可用'))
      }
      el.onclick = () => this.press(card.id, index)
      return el
    }
    const title = chosen ? text('div', '选择换上谁 · B 取消', 'shared-hand-hint') : null
    if (chosen) {
      chosen.targets.forEach((target, i) => {
        if (i < swapKeys.length) list.append(button(chosen, swapKeys[i], target, i))
      })
      const cancel = text('button', 'B 取消', 'shared-cancel')
      cancel.onclick = () => { this.selection = null; this.render() }
      list.append(cancel)
    } else {
      normal.forEach((card, i) => {
        if (i < face.length) list.append(button(card, face[i]))
      })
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
  input(press) {
    if (!this.playable) return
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
    const card = this.cards.filter(c => c.kind !== 'signature')[face.findIndex(key => press[key])]
    if (card) this.press(card.id)
  }
}
