// The battle arena: loading its iframe (or the host's), passing frames, sound and input to it, and
// showing it together with the HTML hand. The arena calls back through window.prologueEngine, so
// the names on engine are a fixed interface.
import { tr, battleLocale } from '../i18n.js'
import * as field from '../field.js'
import * as art from '../art.js'
import * as pad from '../pad.js'
import { SharedHand, battleShape, trainerMarks } from '../shared-hand.js'
import { createWarmup } from '../warmup.js'
import { couchSeat, couchHost, $, ui } from './page.js'
import { roomUrl, ws, state, me, code, onSend, send, localSharedFight } from './session.js'
import { enabled, audio, soundRunning, bindArenaSound, beep } from './sound.js'
import { endsQuietly } from '../story_music.js'
import { toast } from './panels.js'
import * as timing from './timing.js'
import { onReveal, intro, introDone, slowText } from './battle_start.js'

// The state to draw. While a trainer reads the result of a battle, the map they stand on stays behind
// the card, as it last was; the server sends no field then. Only the trainers go on moving.
const stillness = matchMedia('(prefers-reduced-motion: reduce)')
let lastField = null, lastRoom = '', drawn = { from: null, state: null }
export function pictured() {
  if (!state) return state
  if (state.scene.kind === 'field') {
    lastField = state.scene
    lastRoom = code + ' ' + state.players[me]?.region
    return state
  }
  if (state.scene.kind !== 'wildResult' || !lastField || lastRoom !== code + ' ' + state.players[me]?.region) return state
  if (drawn.from !== state) drawn = { from: state, state: { ...state, scene: lastField } }
  return drawn.state
}
// Whether this page shows the field in this frame (in the field, not in a battle or the battle not
// covering it yet); the host draws only such seats.
export const fieldWorld = () => !!(state && ws && pictured().scene.kind === 'field' &&
  (!state.fight || (!engine.controlOnly && !engine.frame?.classList.contains('active'))))
export const sharedHand = new SharedHand((action, value, kind) => {
  if (action !== 'card') return send(action, value)
  beep('confirm')
  playCard(value, kind)
}, couchSeat, {
  load: key => art.loadWild([key]),
  paint: (canvas, key) => field.showPortrait(canvas, key, art.portrait),
  name: key => field.formName(key),
  tick: () => beep(560, .04, 0, .04)
})
// Plays a card. If it is the lit one (timing.js), its moment goes along, and the arena lifts the dark at
// once: while both seats look at one picture that is the friend's arena.
function playCard(value, kind) {
  const answer = timing.answer(kind)
  send('card', answer ? { ...value, timed: answer.claim } : value)
  if (!answer) return
  sharedHand.light(null)
  if (engine.controlOnly) couchHost()?.stopRing?.(answer.ring)
  else engine.push({ ring: answer.ring })
}
// Counts changes of the battle's shape, which invalidate measured positions (arenaSlot).
export let shapeChanges = 0
function shapeBattle() {
  const shape = state?.fight && state.scene.kind === 'wildFight' && !engine.controlOnly && engine.lastFrame?.controls &&
    document.body.dataset.sharedBattle !== '1' ? battleShape($('game').clientWidth, $('game').clientHeight) : ''
  if ((document.body.dataset.battle || '') === shape) return shape
  shapeChanges++
  if (shape) document.body.dataset.battle = shape
  else {
    // Turned to portrait: the arena canvas draws the cards itself, so remove the HTML ones.
    delete document.body.dataset.battle
    if (document.body.dataset.sharedBattle !== '1') sharedHand.clear()
  }
  return shape
}
addEventListener('resize', () => { shapeBattle(); engine.update() })
// Runs when a key was pressed inside the arena (the controller lets go).
let arenaKey = () => {}
export function onArenaKey(fn) {
  arenaKey = fn
}
// In host mode the arena is in the main page and survives a reload of this one: give it back on
// leaving, or it would run on without an owner.
addEventListener('pagehide', () => {
  if (engine.slot || engine.frame) try { arenaHost()?.close(couchSeat, engine.frame) } catch {}
})
// Couch host mode: the host page opens the arena iframe and places it over this page's placeholder
// (.engine.slot, with the arena's CSS). This page still pushes frames, reads controllers and sets
// volume through frame.contentWindow, and the arena still calls back to this engine. Absent with
// ?core=0.
const arenaHost = () => couchHost()?.arenas || null
export const engine = (window.prologueEngine = {
  frame: null,
  slot: null,
  loaded: false,
  failed: false,
  started: '',
  showing: '',
  lastFrame: null,
  endedQuietly: null, // the battle whose music has stopped with it (endsQuietly)
  loading: null,
  recoveries: 0,
  bytes: 0,
  // hold: download and compile, but stop before the last step (warmup.js) until release; calling
  // again without hold for a real battle also lets it continue.
  holding: false,
  held: false,
  release() {
    this.holding = this.held = false
    this.go?.()
    this.go = null
  },
  gate(source) {
    if (!this.holding || source !== this.frame?.contentWindow) return
    this.held = true
    clearTimeout(this.deadline) // waiting on hold does not count towards the loading timeout, which restarts afterwards
    return new Promise(resolve => {
      this.go = () => {
        this.deadline = setTimeout(() => this.error(source), 35000)
        resolve()
      }
    })
  },
  // The sample battle for the arena to play while nobody sees it (battle.html), fetched with the
  // engine. A real battle that is waiting goes first.
  sample: null,
  rehearsal() { return this.rehearsing() ? this.sample : null },
  rehearsing: () => !state?.fight,
  preload(hold = false) {
    if (!hold) this.release()
    if (this.controlOnly || this.frame || this.loading) return
    this.holding = hold
    if (hold) this.sample = fetch('./battle_rehearsal.json').then(r => (r.ok ? r.json() : null), () => null)
    const start = () => new Promise(resolve => {
      if (this.controlOnly || this.frame) { resolve(); return }
      this.finishLoad = resolve
      const src = roomUrl ? './arena/' : './arena/index.html'
      const mount = el => {
        this.frame = el
        this.deadline = setTimeout(() => this.error(el.contentWindow), 35000)
      }
      const arenas = arenaHost()
      if (arenas) {
        // Wait until the host's shell for this seat is loaded; drop it if it was given up meanwhile
        // (controls only, retry).
        arenas.open(couchSeat, src, this).then(el => {
          if (this.finishLoad !== resolve) return arenas.close(couchSeat, el)
          this.slot = $('game').appendChild(document.createElement('div'))
          this.slot.className = 'engine slot'
          mount(el)
        }, error => {
          console.error(error)
          if (this.finishLoad !== resolve) return
          this.completeLoad()
          this.failed = true
          this.update()
        })
        return
      }
      const el = document.createElement('iframe')
      el.title = tr('对战场')
      el.className = 'engine'
      el.src = src
      el.allow = 'autoplay'
      $('game').appendChild(el)
      mount(el)
    })
    const host = couchHost()
    this.loading = (host ? host.queueArena(start, couchSeat) : start()).finally(() => {
      this.loading = null
    })
  },
  roleId: '',
  locale: battleLocale, // read by battle.html
  controlOnly: false,
  chooseRenderer(id, render) {
    if (state?.fight?.id !== id) return
    const control = !render
    if (this.roleId === id && this.controlOnly === control) return
    const wasControl = this.controlOnly
    this.roleId = id
    this.controlOnly = control
    document.body.toggleAttribute('data-control-only', control)
    if (control) {
      // A running engine is only put to sleep: starting another for this seat's next own battle
      // would freeze both seats for seconds. One still loading is given up.
      if (this.loaded) this.park()
      else this.releaseRenderer()
      this.sync({fight: state.fight})
    } else {
      sharedHand.clear()
      if (wasControl) {
        this.started = ''
        this.showing = ''
      }
      this.failed = false
      this.preload()
      if (this.loaded) {
        this.sync({fight: state.fight})
        if (this.lastFrame?.id === id && this.showing !== id) this.push(this.lastFrame)
      }
    }
    this.update()
  },
  // Puts the loaded arena away between battles, or while the other seat's shows the shared one.
  park() {
    this.showFrame(false)
    this.push({ stop: true })
    this.started = ''
    this.showing = ''
  },
  releaseRenderer() {
    this.completeLoad()
    this.dropFrame()
    this.loaded = false
    this.failed = false
    this.bytes = 0
    this.started = ''
    this.showing = ''
  },
  // Removes arena iframe and placeholder (the host closes the one it opened).
  dropFrame() {
    if (this.slot) arenaHost()?.close(couchSeat, this.frame)
    else this.frame?.remove()
    this.slot?.remove()
    this.slot = null
    this.frame = null
  },
  // Shows or hides the arena; the placeholder changes with it and the host follows.
  showFrame(on) {
    this.frame?.classList.toggle('active', !!on)
    this.slot?.classList.toggle('active', !!on)
  },
  completeLoad() {
    this.holding = this.held = false
    this.go = null
    clearTimeout(this.deadline)
    this.finishLoad?.()
    this.finishLoad = null
  },
  ready(source) {
    if (source !== this.frame?.contentWindow) return
    this.loaded = true
    // After a click the focus stays in the arena window: forward its keys, or the player could not
    // walk after the battle.
    if (!couchSeat && !source.keysShared) {
      source.keysShared = true
      source.addEventListener('keydown', e => { arenaKey(); window.onkeydown?.(e) }, true)
      source.addEventListener('keyup', e => window.onkeyup?.(e), true)
    }
    this.sample = null
    this.completeLoad()
    this.push({ mute: !enabled })
    this.mixAudio()
    this.centreSound()
    if (state?.fight) {
      send('load')
      this.started = state.fight.id
      this.mixAudio()
      if (this.lastFrame?.id === state.fight.id) this.push(this.lastFrame)
    }
    this.update()
  },
  mount(id, source) {
    if (source !== this.frame?.contentWindow || state?.fight?.id !== id) return
    this.showing = id
    send('mount', id)
    this.update()
  },
  push(msg) {
    if (this.loaded) this.frame.contentWindow.arenaPush(msg)
  },
  // The window of the arena, or null when it could not be loaded: then the browser shows a page of its own
  // there, and only asking that one for anything already throws.
  reach() {
    try {
      const page = this.frame?.contentWindow
      void page?.arenaPush
      return page || null
    } catch {
      return null
    }
  },
  // While both seats look at one arena its sound comes from the middle, else from the side of the seat.
  // Asked again when the arena is ready, for before that nobody there listens.
  centreSound(on = document.body.dataset.sharedBattle === '1') {
    this.reach()?.arenaSharedAudio?.(on)
  },
  mixAudio() {
    const volume=audio.getVolumes()
    this.reach()?.arenaAudioSettings?.({
      enabled, unlocked:soundRunning(), volume:volume.master*volume.sfx,
      musicVolume:couchSeat || this.endedQuietly === this.started ? 0 : volume.master*volume.music
    })
  },
  battleSfx(priority) {
    if(window.__audio)window.__battleSound={priority,count:(window.__battleSound?.count||0)+1}
  },
  pad(input) {
    if (this.loaded)
      this.frame.contentWindow.arenaPad?.({
        nav: input.nav, ...input.press, hint: input.hint || '', color: couchSeat === 2 ? '8fe6ff' : 'ffe27a',
        names: Object.fromEntries(['A', 'B', 'X', 'Y', 'LB'].filter(k => pad.battleKey(k) !== k).map(k => [k.toLowerCase(), pad.battleKey(k)])),
      })
  },
  sync({ fight, frame }) {
    timing.battle(fight.id)
    if ((this.loaded || this.controlOnly) && this.started !== fight.id) {
      send('load')
      this.started = fight.id
      this.mixAudio()
      if (this.showing === fight.id) send('mount', fight.id)
    }
    if (frame) {
      frame.evolutionLocked = true
      frame.trainers = trainerMarks(fight.trainers, me, couchSeat)
      frame.timing = timing.keys(fight.trainers)
      frame.calm = stillness.matches
      timing.read(frame)
      sharedHand.light(timing.lit())
      sharedHand.next.read(frame)
      frame.battleMusic = state.scene.trial ? 'battle_hard' : 'battle'
      frame.quiet = !!state.quiet
      this.lastFrame = frame
      // Then the arena draws nothing of the hand over the field.
      frame.pageHand = !!shapeBattle() || document.body.dataset.sharedBattle === '1'
      if (endsQuietly(frame, state.quiet)) {
        this.endedQuietly = fight.id
        this.mixAudio()
      }
      if (!this.controlOnly) {
        this.push(frame)
        if (couchHost()) couchHost().stopRing = ring => this.push({ ring })
      }
    }
    if (this.controlOnly && this.lastFrame?.id === fight.id && this.lastFrame.controls && this.showing !== fight.id) {
      this.showing = fight.id
      send('mount', fight.id)
    }
  },
  stop() {
    intro.stop()
    this.park()
    this.lastFrame = null
    timing.forget()
    this.recoveries = 0
    this.roleId = ''
    this.controlOnly = false
    document.body.removeAttribute('data-control-only')
    delete document.body.dataset.sharedBattle
    delete document.body.dataset.battle
    sharedHand.clear()
    $('game').classList.remove('combat')
  },
  // The arena's own hand (portrait phones): whom the player wants next.
  framed(unit) {
    sharedHand.next.say(unit)
  },
  // A card of it.
  play(value) {
    playCard(value, this.lastFrame?.controls?.cards.find(card => card.id === value?.card_id)?.kind)
  },
  next() {
    toast(tr('结算中…'))
  },
  options() {
    $('sound').click()
    toast(enabled ? tr('声音已开启') : tr('声音已关闭'))
  },
  progress(n, source) {
    if (source !== this.frame?.contentWindow) return
    this.bytes = n
    this.update()
  },
  error(source) {
    if (source !== this.frame?.contentWindow) return
    this.completeLoad()
    this.loaded = false
    this.showing = ''
    this.showFrame(false)
    this.failed = true
    this.update()
  },
  contextLost(source) {
    if (!couchSeat || source !== this.frame?.contentWindow) return
    this.error(source)
    if (this.recoveries++ > 0) return
    if (this.lastFrame) this.lastFrame = { ...this.lastFrame, events: [] }
    this.dropFrame()
    this.started = ''
    this.bytes = 0
    this.failed = false
    const retry = () => this.preload()
    if (this.loading) this.loading.finally(retry)
    else retry()
    this.update()
  },
  // During the intro the text card stays behind it: screen readers still find it, and it keeps the
  // arena visible and rendering. If loading fails it shows as usual.
  behind(msg = '', waiting = false, both = false) {
    $('loading').classList.toggle('behind', intro.busy && !this.failed)
    // no "waiting for your friend" in couch play, where they sit side by side; both: for them too
    if (intro.busy && (!couchSeat || both) && waiting) intro.say(msg)
  },
  update() {
    if (!state?.fight || !$('progress')) return
    const f = state.fight, slow = slowText(f.id, this.failed || f.id === this.showing, () => this.update())
    if (this.controlOnly) {
      const visible = this.showing === f.id && f.mounted.every(Boolean) && introDone(f.id, null)
      this.behind(slow, !!slow, true)
      $('progress').textContent = visible ? (f.count ? tr('准备　{count}', { count: Math.ceil(f.count) }) : '') : slow || tr('正在同步双方阵容…')
      $('loading').hidden = visible && !f.count
      $('loading').classList.toggle('countdown', visible)
      $('game').classList.toggle('combat', visible)
      sharedHand.update(this.lastFrame, visible && f.count === 0 && !state.scene.ending, ui)
      return
    }
    // Must be a boolean: co-op scenes have no joining, and with undefined classList.toggle would
    // flip the arena on and off.
    const up = !!(f.id === this.showing && (f.mounted.every(Boolean) || (state.scene.joining && this.frame?.classList.contains('active'))))
    // With ?core=0 a merged battle leaves only 1 px of the arena for the main page to copy; the
    // reveal animation would override that clipping and show behind the cards.
    const visible = up && introDone(f.id, localSharedFight() && !arenaHost() ? null : this.frame)
    let waiting = false
    const msg = this.failed
      ? tr('加载失败，刷新可重连')
      : !this.loaded
        ? slow || tr('正在载入战场…')
        : (state.scene.joining && !f.mounted.every(Boolean)) || !f.loaded[1 - me]
          ? (waiting = true, tr('等好友载入战场…'))
          : !visible
            ? slow || tr('正在同步双方阵容…')
            : f.count > 0
              ? tr('准备　{count}', { count: Math.ceil(f.count) })
              : ''
    $('progress').textContent = msg
    $('loading').hidden = visible && !msg
    $('loading').classList.toggle('countdown', visible)
    this.behind(msg, waiting || !!slow, !!slow && msg === slow)
    this.showFrame(visible)
    if (visible) battleKeyHint()
    $('game').classList.toggle('combat', visible)
    if (shapeBattle() || document.body.dataset.sharedBattle === '1') {
      sharedHand.update(this.lastFrame, visible && f.count === 0 && !state.scene.ending, ui)
    }
  },
})
// Controls for the warm-up (warmup.js): used by this page alone, and by couch.js through 1P's page.
export const warmEngine = {
  open: () => engine.preload(true),
  held: () => engine.held,
  go: () => engine.release(),
  loaded: () => engine.loaded,
  failed: () => engine.failed,
  fighting: () => !!state?.fight,
}
export const warm = createWarmup(warmEngine)
onSend(() => warm.touch())
bindArenaSound(engine)
onReveal(() => engine.update())
// Solo keyboard play of cards: same path as the controller, with the real keys on the cards.
let keyHintFor = null
const keysPlay = () => !couchSeat && !couchHost() && !!state?.fight && !!engine.frame?.classList.contains('active') &&
  !document.documentElement.hasAttribute('data-gamepad') && !document.documentElement.hasAttribute('data-touch')
function battleKeyHint(again) {
  if (keyHintFor && pad.fingers()) { // a finger after the keys: the line and the letters on the cards go
    keyHintFor = null
    engine.pad({ press: {}, hint: '' })
  }
  if (!keysPlay() || (!again && keyHintFor === state.fight.id)) return
  keyHintFor = state.fight.id
  engine.pad({ press: {}, hint: tr('E / Q / F / R 出牌 · 空格 绝招 · A / D 选下一只') })
}
// Shows the hint again when the arena next opens.
export function forgetKeyHint() {
  keyHintFor = null
}
export function battleKeyDown(e, k) {
  const key = pad.BATTLE_KEYS[k], nav = { arrowleft: 'left', arrowright: 'right', a: 'left', d: 'right' }[k]
  if (!key && !nav || !keysPlay() || ui.querySelector('dialog[open]')) return false
  e.preventDefault()
  if (e.repeat) return true
  if (document.body.dataset.battle) {
    sharedHand.input(key ? { [key]: true } : {}, nav)
    return true
  }
  battleKeyHint(true)
  engine.pad({ nav, press: key ? { [key]: true } : {}, hint: tr('E / Q / F / R 出牌 · 空格 绝招 · A / D 选下一只') })
  return true
}
