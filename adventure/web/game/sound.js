// Sound of this page: the music switch, effects and which music fits the current state. In couch
// play the host page plays everything and this module passes it on. The sounds themselves are in
// audio.js and story_music.js.
import { tr } from '../i18n.js'
import { createAudio, chapterMusic, musicPlayer } from '../audio.js'
import { cueToday, storyScene, fightSting, townSound, villageSound } from '../story_music.js'
import { couchSeat, couchHost, storePrefix, $, remember } from './page.js'
import { outdoorCount, zoneLooks, zoneMusic, regionIds, state, me } from './session.js'

export let enabled = false

// Effects and field music are synthesised by audio.js. In couch play 2P plays only effects and
// leaves music to 1P.
export const audio = createAudio({ role: couchSeat === 2 ? 'secondary' : 'primary', stereo: !!couchSeat, prefix: storePrefix + 'summer.audio.' })
if (new URL(location.href).searchParams.has('debug')) window.__audio = audio
const playMusic = musicPlayer(audio)
// Couch host mode (default in couch.html): the host page plays all sound (couchHost().sound) and
// this page creates no AudioContext. Effects, music, switches and unlocking are passed on with the
// seat, and audio here only keeps the volume settings. Absent with ?core=0, where this page plays
// by itself.
const hostSound = () => couchHost()?.sound || null
export const soundRunning = () => (hostSound() ? hostSound().state() : audio.stats().state) === 'running'
// The arena follows the switch and the volumes; arena.js hands its engine over at load.
let arena = null
export function bindArenaSound(engine) {
  arena = engine
}
// What to refresh after the music switch changed.
let switched = () => {}
export function onSoundSwitch(fn) {
  switched = fn
}
export function unlockSound() {
  const h = hostSound()
  return (h ? h.unlock() : audio.unlock()).then(() => arena.mixAudio())
}
// beep('caught') plays a named effect; beep(frequency, duration, delay) becomes a ui blip of that
// pitch.
export function beep(hz = 580, sec = 0.1, delay = 0, opts) {
  if (!enabled) return
  const o = typeof hz === 'string' ? { delay, ...(opts || {}) } : { delay, pitch: Math.round(12 * Math.log2(hz / 580)) }
  const today = cueToday(typeof hz === 'string' ? hz : 'ui', o, state?.quiet), h = hostSound()
  if (!today) return
  return h ? h.play(couchSeat, ...today, audio.getVolumes()) : audio.play(...today)
}
// Field, rooms, fishing, wild battles and their results use synthesised music; the prologue and
// gyms use mp3 files.
function fieldScene() {
  const k = state?.scene.kind
  if (!state || !['field', 'wildResult'].includes(k)) return null
  if (k === 'wildResult') return { mode: 'result' }
  const s = state.scene, region = state.players[me]?.region ?? 9
  const night = Math.abs((s.minutes ?? 720) / 60 - 12) > 5
  const sky = s.trip?.sky || '晴' // i18n: skip
  // In snow regions it snows silently; caves and rooms hear muffled rain and thunder from outside.
  const land = zoneLooks[region] || {}, snow = land.particles === 'snow'
  const rain = sky === '雷雨' ? snow ? false : 'storm' : !snow && !['晴', '薄雾'].includes(sky) // i18n: skip
  const near = !!s.trip?.spots?.some(p => p.id === 'raikou')
  if (s.lines?.[me]) return { mode: 'fishing', region, night, rain }
  // Chapter 5: sparse music around the lab after the incident, storm drums in the canyon
  // (audio.chapterMusic).
  const special = chapterMusic(zoneMusic[region], regionIds[region], s.trip?.chapter5, sky)
  const town = townSound(regionIds[region], state.players[me]?.pos)
  if (town?.music) return { mode: 'field', region, night: false, rain, muffled: true, ...town }
  if (region >= outdoorCount) return special ? { mode: 'field', region, night, rain, muffled: true, music: special } : { mode: 'indoor', region, rain }
  // The old village in Red Rock Valley has its own tune and beds, without rain or day and night.
  const village = villageSound(s.trip?.valley)
  if (village) return { mode: 'field', region, night: village.music ? false : night, rain: village.music ? false : rain, near, music: village.music || special, beds: village.music || !rain && !night ? village.beds : undefined }
  return { mode: 'field', region, night, rain, near, muffled: !!land.roof, music: special, fog: sky === '薄雾', voice: town?.voice }
}
// Battle track of the other couch seat, '' while it is not in a battle.
let otherBattleMusic = ''
export function setOtherBattle(track) {
  if (otherBattleMusic === track) return
  otherBattleMusic = track
  music()
}
export function battleMusic() {
  return state?.fight || state?.scene.kind === 'wildFight'
    ? (state.scene.trial ? 'battle_hard' : 'battle') : ''
}
export function music() {
  // In host mode 2P leaves the music alone, because the host plays 1P's.
  if (couchSeat === 2) {
    if (!hostSound()) playMusic({})
    return
  }
  const h = hostSound(), apply = m => (h ? h.music(m, audio.getVolumes()) : playMusic(m))
  const tracks = [battleMusic(), otherBattleMusic]
  const sharedBattle = couchSeat ? (tracks.includes('battle_hard') ? 'battle_hard' : tracks.find(Boolean)) : ''
  const current = sharedBattle || 'menu'
  if (!enabled) return apply({})
  // The battle engine plays battle music, so the web music stops on entering one. The packet that
  // enters a boss, gym or legend battle plays its opening sting once.
  const sting = battleMusic() && fightSting(state)
  if (sting) beep(sting.cue, 0, 0, sting)
  if (!couchSeat && battleMusic()) return apply({ reset: true })
  // While 2P fights and 1P is in the field the battle music plays, but the story state is still
  // recorded, so that 1P's own battle does not miss its sting.
  const story = storyScene(fieldScene(), state, me, regionIds), scene = sharedBattle ? null : story
  if (!scene && !sharedBattle && state?.quiet && state.scene.kind === 'wildResult') return apply({})
  if (scene) return apply({ scene, rest: !!state.resting })
  const volumes = audio.getVolumes()
  apply({ track: current, cut: !!sharedBattle, volume: sharedBattle ? volumes.master * volumes.music * .5 :
    (state?.resting ? .045 : .24) * volumes.master })
}
$('sound').onclick = () => {
  setMusic(!enabled)
  beep()
}
export function setMusic(on, shared = false) {
  if (couchSeat === 2 && !shared) {
    couchHost()?.setSound(on)
    return
  }
  if (enabled === on && shared) return
  enabled = on
  if (couchSeat !== 2) remember('prologue.music', on ? '1' : '0')
  audio.setEnabled(enabled)
  hostSound()?.enable(enabled)
  if (enabled) unlockSound()
  arena.mixAudio()
  arena.push({ mute: !enabled })
  $('sound').textContent = enabled ? tr('音乐 开') : tr('音乐 关')
  music()
  switched()
}
