// The intro between field and arena: whom it shows and when the arena may appear. The animation is
// battle_intro.js.
import { tr } from '../i18n.js'
import * as field from '../field.js'
import * as art from '../art.js'
import * as world from '../world.js'
import { createIntro, introLine, nextExpected, wallOf } from '../battle_intro.js'
import { ROOMS } from '../rooms/rooms.js'
import { couchSeat, couchHost, storePrefix, $, remember, reducedMotion } from './page.js'
import { outdoorCount, state, me, localSharedFight } from './session.js'
import { fieldShot } from './battle_backdrop.js'

// Battle intro (battle_intro.js). In couch play each seat shows its own; entering a co-op challenge
// together they form one picture, creatures on the left and the opponent on the right.
let reveal = () => {}
export function onReveal(fn) {
  reveal = fn
}
export const intro = createIntro({ root: $('game'), onReveal: () => reveal(), reduced: () => reducedMotion(),
  since: step => couchHost()?.introClock?.(step) || 0 })
// Time of day and weather in the field, for the sky of the intro.
let fieldMinutes = 720, fieldWeather = ''
export function noteTime(minutes, weather) {
  fieldMinutes = minutes
  fieldWeather = weather
}
let introKey = ''
addEventListener('resize', () => intro.resize($('game').clientWidth, $('game').clientHeight))
export function startIntro(a, arena) {
  const id = state.fight?.id
  // Reconnected or redrawn while the arena is already showing or this battle's intro has started:
  // do not play it.
  if (!id || intro.id === id || arena.frame?.classList.contains('active')) return
  const mine = state.players[me], other = state.players[1 - me], together = !!(a.coop || a.joining)
  // Only one picture when the other seat really shows the other half, or the opponent would be
  // missing.
  const side = couchSeat && a.trial && a.coop && !a.joining && !a.duel && !state.solo && couchHost()?.paired?.() ? document.documentElement.dataset.side : ''
  const pals = side ? state.players : together && other ? [mine, other] : [mine]
  const foeKey = a.key
  const size = form => world.battleSizes?.[form] || 1 // as large, against each other, as in the battle
  const cast = () => [pals.map(p => ({ size: size(p.lead), sheet: art.walkStrip(world.ids[p.lead], 6, 'Walk', p.shiny) })),
    { size: size(foeKey) * (a.foeSize || 1), sheet: art.walkStrip(world.ids[foeKey], 2, 'Idle') }]
  const [team, foe] = cast()
  // The switch from merged to split view happens in the next frame, so compute for half a screen
  // already.
  const w = couchSeat ? Math.floor(parent.innerWidth / 2) : $('game').clientWidth
  introKey = 'intro.ms.' + (arena.loaded ? 'warm' : 'cold')
  let expected = NaN
  try { expected = +localStorage.getItem(storePrefix + introKey) } catch {}
  const region = mine.region ?? 9, kind = a.met || 'wild'
  intro.start({
    id, side, team, foe, kind, width: w, height: $('game').clientHeight, expected, shot: fieldShot(),
    look: world.look(region), indoor: region >= outdoorCount, room: region >= outdoorCount ? wallOf(world.index?.regionIds?.[region], ROOMS[world.index?.regionIds?.[region]]) : null, beach: world.onBeach(region, mine.pos), floor: a.floor, smoke: a.smoke, minutes: fieldMinutes, weather: fieldWeather,
    line: introLine(id, { mine: field.formName((side ? state.players[0] : mine).lead), foe: foeKey ? field.formName(foeKey) : tr('对手'), kind }),
  })
  if (team.some(m => !m.sheet) || !foe.sheet) {
    art.loadWild([...pals.map(p => p.lead), foeKey].filter(Boolean), ['Walk', 'Idle'])
      .then(() => { if (intro.id === id) intro.cast(...cast()) }).catch(() => {})
  }
}
// The first picture of a battle usually takes a few seconds, on a busy computer up to a minute. After
// a while the page says so, once and calmly. showing: whether the picture is there; again: redraws.
const SLOW = 15000
let waitId = '', waitSince = 0
export function slowText(id, showing, again) {
  if (waitId !== id) {
    waitId = id
    waitSince = performance.now()
    setTimeout(() => { if (waitId === id) again() }, SLOW + 50)
  }
  return showing || performance.now() - waitSince < SLOW ? '' : tr('比平时慢一些，再等等就好。')
}
// Whether the arena may show: only after the end of the intro (the opponent jumps out, the ball
// closes), or at once without an intro.
export function introDone(id, arena) {
  if (intro.id !== id) return true
  if (introKey) {
    const key = introKey
    introKey = ''
    let before = NaN
    try { before = +localStorage.getItem(storePrefix + key) } catch {}
    remember(key, nextExpected(before, intro.elapsed()))
  }
  if (!intro.ready(state.fight.count)) return false
  // while merged halves turn into three columns, the round button would hang over nothing
  intro.open(arena, !localSharedFight())
  return true
}
