// Screen for choosing the first companion.
import { tr } from '../i18n.js'
import * as art from '../art.js'
import * as pad from '../pad.js'
import { $ } from './page.js'
import { partners, state, me, send, ok } from './session.js'
import { btn, on, panel } from './panels.js'
import { types } from './companions.js'

let choice = []
// A new choice begins with the creature already picked, if any.
export function startChoice() {
  choice = [...(state.scene.pending || state.players[me].team)]
}
export function picker() {
  const mine = state.ready[me]
  const scroll = $('grid')?.scrollTop || 0
  if (mine && Array.isArray(state.scene.pending)) choice = [...state.scene.pending]
  panel(
    '<div class="picker-top"><div class="badge">' + tr('海风研究所') + '</div><h2>' + tr('选一只同行的伙伴') + '</h2></div><div class="picks" id="grid">' +
      partners
        .map(
          (p, i) =>
            '<button id="pick' +
            i +
            '" style="--tone:' +
            types[p.type][1] +
            '"><canvas width="48" height="48"></canvas><span>' +
            p.name +
            '</span><b>' +
            types[p.type][0] +
            '</b></button>',
        )
        .join('') +
      '</div><div class="pick-actions"><div id="detail" role="status"></div>' + btn('ok', tr('确定'), 'gold') + '</div>',
    'selection',
  )
  function toggle(i) {
    if (mine) return
    // With a controller, A on the creature already chosen goes on to the button below.
    if (choice[0] === i && pad.marked()) return void pad.mark($('ok'))
    choice = [i]
    refresh()
  }
  function refresh() {
    partners.forEach((item, i) => {
      const b = $('pick' + i),
        active = choice.includes(i)
      b.classList.toggle('selected', active)
      b.setAttribute('aria-pressed', active)
      b.disabled = mine
      b.querySelector('b').textContent = (active ? '✓ ' : '') + types[item.type][0]
    })
    $('detail').textContent = mine ? tr('等待{name}…', { name: state.players[1 - me].name }) : ''
    $('ok').disabled = !choice.length
    $('ok').textContent = mine
      ? tr('重新选择')
      : choice.length
        ? tr('就选{name}', { name: partners[choice[0]].name })
        : tr('确定')
  }
  partners.forEach((p, i) => {
    art.portrait($('pick' + i).firstChild, i, true)
    on('pick' + i, () => toggle(i))
  })
  refresh()
  $('grid').scrollTop = scroll
  on('ok', () => (mine ? send('cancel') : ok(choice)))
}
