// Deciding together: both players hold the same button until both bars are full (server/field/
// dialogue.py, JOINT). A holds the first choice, B the second, X leaves the talk.
import { tr } from './i18n.js'

export const NEED = 1.1 // seconds, as HOLD on the server

// Build the two large choices. keys: how A, B and X are called here; press(cmd) and leave() are for
// the pointer; names: both trainers.
export function pledgeChoices(root, joint, labels, names, keys, { press, leave, rest = [], pick }) {
  const row = document.createElement('div')
  row.className = 'pledges'
  joint.cmds.forEach((cmd, n) => {
    const b = document.createElement('button')
    b.type = 'button'
    b.className = 'pledge ' + (n ? 'second' : 'first')
    b.dataset.pledge = cmd
    b.tabIndex = -1
    const cap = document.createElement('kbd'), text = document.createElement('b')
    cap.textContent = n ? keys.b : keys.a
    text.textContent = labels[cmd]
    b.append(cap, text)
    names.forEach((name, seat) => {
      const line = document.createElement('span')
      line.className = 'pledgeBar seat' + (seat + 1)
      line.dataset.seat = seat
      line.innerHTML = '<em></em><i></i>'
      line.firstChild.textContent = name
      b.append(line)
    })
    b.addEventListener('pointerdown', e => { e.preventDefault(); press(cmd) })
    for (const kind of ['pointerup', 'pointerleave', 'pointercancel']) b.addEventListener(kind, () => press(null))
    b.addEventListener('contextmenu', e => e.preventDefault())
    row.append(b)
  })
  const foot = document.createElement('div')
  foot.className = 'pledgeFoot'
  const hint = document.createElement('small')
  foot.append(hint)
  for (const [cmd, label] of rest) {
    const b = document.createElement('button')
    b.type = 'button'
    b.textContent = label + ' · ' + keys.y
    b.onclick = () => pick(cmd)
    foot.append(b)
  }
  const out = document.createElement('button')
  out.type = 'button'
  out.className = 'pledgeLeave'
  out.textContent = tr('先商量一下') + ' · ' + keys.x
  out.onclick = leave
  foot.append(out)
  root.append(row, foot)
}

// pledges: per seat [cmd, seconds held] or null; age: seconds since they arrived.
export function paintPledges(root, joint, pledges, age, names) {
  const full = pledges.map(p => p ? Math.min(1, (p[1] + age) / NEED) : 0)
  for (const b of root.querySelectorAll('.pledge')) for (const line of b.querySelectorAll('.pledgeBar')) {
    const seat = +line.dataset.seat, on = pledges[seat]?.[0] === b.dataset.pledge
    line.style.setProperty('--full', on ? full[seat] : 0)
    line.classList.toggle('full', on && full[seat] >= 1)
  }
  const hint = root.querySelector('.pledgeFoot small')
  if (!hint) return
  const [a, b] = pledges
  const text = !joint.here ? tr('等{name}过来，两个人一起决定', { name: joint.mate })
    : a && b && a[0] !== b[0] ? tr('你们选的不一样，再商量一下')
    : a && b ? tr('一起按住……')
    : a || b ? tr('等{name}也按住同一个', { name: names[a ? 1 : 0] })
    : tr('两个人一起长按，选同一个才算数')
  if (hint.textContent !== text) hint.textContent = text
}
