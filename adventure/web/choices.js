// The choices of a talk: one row each, with a large key and a ring that fills while somebody holds
// it, next to their name. Used by the story box, the card and the shared box of couch play. Some
// decisions need both trainers (server/field/dialogue.py, JOINT): then both rings have to be full.
import { tr } from './i18n.js'
import { fingers } from './pad.js'

export const HOLD = .55 // seconds for a choice of one's own
export const BOTH = 1.1 // seconds for a decision of both, as HOLD on the server
export const SLOTS = ['a', 'b', 'y', 'x'] // the key of each row; leaving takes the next free one

const button = (className, text) => {
  const b = document.createElement('button')
  b.type = 'button'
  b.className = className
  b.textContent = text
  b.tabIndex = -1
  return b
}
// keys: one label for everybody, or one per seat when both use the same keyboard.
export function caps(keys, slot) {
  const box = document.createElement('span')
  box.className = 'pickKeys'
  keys.forEach((key, seat) => {
    const cap = document.createElement('kbd')
    cap.className = keys.length > 1 ? 'seat' + (seat + 1) : 'key-' + slot
    cap.textContent = key
    box.append(cap)
  })
  return box
}

// rows: [label, difficulty, whether it does not go now]; keys(slot) lists the labels of a key; press(n or null) is a pointer
// held on row n; leave: [label, function, slot] or null.
export function drawChoices(root, rows, keys, press, leave) {
  root.querySelector('.answers')?.remove()
  const box = document.createElement('div')
  box.className = 'answers'
  rows.forEach(([label, grade, shut], n) => {
    const b = button('pick', '')
    b.dataset.pick = n
    if (grade) b.dataset.difficulty = grade
    if (shut) { b.classList.add('shut'); b.setAttribute('aria-disabled', 'true') }
    const text = document.createElement('b'), who = document.createElement('span')
    text.textContent = label
    who.className = 'pickWho'
    for (const seat of [1, 2]) {
      const one = document.createElement('span')
      one.className = 'holder seat' + seat
      one.hidden = true
      one.innerHTML = '<em></em><i></i>'
      who.append(one)
    }
    b.append(caps(keys(SLOTS[n]), SLOTS[n]), text, who)
    b.addEventListener('pointerdown', e => {
      e.preventDefault()
      press(n)
      // On the window: this row may be drawn anew before the finger is lifted.
      const ends = ['pointerup', 'pointercancel']
      const end = () => { for (const kind of ends) removeEventListener(kind, end); press(null) }
      for (const kind of ends) addEventListener(kind, end)
    })
    b.addEventListener('pointerleave', () => press(null))
    b.addEventListener('contextmenu', e => e.preventDefault())
    box.append(b)
  })
  const foot = document.createElement('div')
  foot.className = 'pickFoot'
  foot.append(document.createElement('small'))
  if (leave) {
    const b = button('pickLeave', '')
    b.append(caps(keys(leave[2]), leave[2]), leave[0])
    b.onclick = leave[1]
    foot.append(b)
  }
  box.append(foot)
  root.append(box)
  fitted.delete(root)
}

// Answers stand side by side, more than two of them two and two, so that the box stays low.
// When a pair would need a second line, or more answers a fourth, each gets a row of its own.
const fitted = new WeakMap()
function fit(root) {
  const box = root.querySelector('.answers'), width = box?.clientWidth
  if (!width || fitted.get(root) === width) return
  fitted.set(root, width)
  box.classList.add('beside')
  const answers = [...box.querySelectorAll('.pick > b')]
  const most = answers.length < 3 ? 1.6 : 4.2
  const wraps = answers.some(b => b.offsetHeight > most * parseFloat(getComputedStyle(b).fontSize))
  box.classList.toggle('beside', !wraps)
}

// holds: [{seat, at, full}] for the trainers holding a row; names: null when playing alone.
export function paintChoices(root, holds, names, hint) {
  fit(root)
  for (const row of root.querySelectorAll('.pick')) {
    let any = false
    row.querySelectorAll('.holder').forEach((one, seat) => {
      const hold = holds.find(h => h.seat === seat && h.at === +row.dataset.pick)
      if (one.hidden !== !hold) {
        one.hidden = !hold
        one.firstChild.textContent = names?.[seat] || ''
      }
      if (!hold) return
      any = true
      one.lastChild.style.setProperty('--full', hold.full.toFixed(3))
      one.classList.toggle('full', hold.full >= 1)
    })
    row.classList.toggle('held', any)
  }
  const small = root.querySelector('.pickFoot small')
  if (small && small.textContent !== hint) small.textContent = hint
}

// One answers for both, for the friend is not there (own_choice, server/field/dialogue.py).
export const ownHint = name => tr('{name}这会儿不在，这次你来定', { name })
// What to say under a decision of both.
export function jointHint(joint, holds, names) {
  const [a, b] = [0, 1].map(seat => holds.find(h => h.seat === seat))
  if (joint.host != null) {
    const alone = holds.find(h => h.at === 1)
    return alone ? tr('这次让{name}自己玩', { name: names[joint.host] }) : tr('{name}在等{mate}，长按加入', { name: names[joint.host], mate: names[1 - joint.host] })
  }
  const yields = joint.settle && holds.find(h => h.at === 1)
  if (yields) return tr('这次听{name}的', { name: names[1 - yields.seat] })
  if (joint.settle && a && !b || joint.settle && b && !a) return tr('{name}也长按「决胜负」才开打', { name: names[a ? 1 : 0] })
  if (joint.settle) return tr('两个人都长按「决胜负」才开打')
  if (joint.chief != null && joint.gone) {
    const who = { name: names[joint.chief], mate: names[1 - joint.chief] }
    return joint.gone === 'won' ? tr('{mate}赢了，可是这会儿不在，这次{name}来定', who) : tr('{mate}这会儿不在，这次{name}来定', who)
  }
  return joint.chief != null && joint.gave ? tr('这次{name}说了算', { name: names[joint.chief] })
    : joint.chief != null ? tr('{name}赢了，这次{name}说了算', { name: names[joint.chief] })
    : joint.split && !a && !b ? tr('刚才没谈拢。再选得不一样，就比一场决定！')
    : !joint.here ? tr('等{name}过来，两个人一起决定', { name: joint.mate })
    : a && b && a.at !== b.at ? tr('你们选的不一样，再商量一下')
    : a && b ? tr('一起按住……')
    : a || b ? tr('等{name}也长按同一个', { name: names[a ? 1 : 0] })
    : fingers() ? tr('两个人一起长按同一个') : tr('两个人一起长按同一个按键')
}
