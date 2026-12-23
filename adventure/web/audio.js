// Procedural audio: everything is synthesised with the Web Audio API and no files are loaded. See
// createAudio().
// - Signal path: voices, music or effects bus, master volume, compressor, limiter, output, so it
//   never clips.
// - Music is generated bar by bar and loops after 64 bars; a look-ahead scheduler (every 25 ms,
//   0.15 s ahead) places the notes.
// - Every voice disconnects its nodes when it ends and is counted; stats() shows active voices, to
//   catch leaks.
// - In couch play with two iframes, secondary plays effects only, or the music would be heard
//   twice.
// - Story moods (MOODS): requested by scene.story and, after the hysteresis of createStoryDirector,
//   override the region's music. The table of story moments is in story_music.js.
// - Ambient beds (waves, wind, birds, crickets, drips, rain) have their own bus that follows effect
//   volume and mute. They use looped noise or pre-rendered buffers and create no nodes in the
//   scheduler.

import { variantFor } from './story_music.js'
import { rumbles, wallClock } from './weather.js'

const PREFIX_DEFAULT = 'summer.audio.'
const LOOKAHEAD = 0.15 // scheduling horizon (s)
const TICK_MS = 25 // scheduler interval
const FADE = 1.5 // fade of ambient beds and rain, and fade-in of a new tune
const FADE_OUT = 1.2 // fade-out of the old tune
const HANDOVER = 0.7 // the new tune waits until the old one has faded this long (about -45 dB), so two melodies never overlap
const FADE_STOP = 0.35 // fade when synthesised music stops for a battle or an mp3
const RESUME_MS = 180000 // returning to the same tune within three minutes resumes at its phrase (rooms, battles)
const MAX_SFX = 12 // most effect groups at once
const CYCLE_BARS = 64 // length of the music loop (bars)

// The 12 original outdoor regions and their musical family, by index in NAMES of regions.py: 0
// Misty Pines, 1 North Wind mountain, 2 Moonview Cave, 3 Red Rock Valley, 4 Evergreen Forest, 5
// Windmill Meadow, 6 ranch, 7 Starfall Lake, 8 rocky shore, 9 Tide Town, 10 White Sand Beach, 11
// Shipwreck Bay. Red Rock Valley is 'mountain' for its wind, all that remains when the village is
// gone; its tune is its own (hearth).
export const REGION_FAMILY = ['forest', 'mountain', 'cave', 'mountain', 'forest', 'meadow',
  'meadow', 'sea', 'sea', 'town', 'sea', 'sea']
// Each of the 12 has a composed tune (key of TUNES), in the same order.
export const REGION_TUNE = ['pines', 'wind', 'moon', 'hearth', 'evergreen', 'windmill',
  'ranch', 'starfall', 'shore', 'tide', 'sand', 'bay']
export const FAMILIES = ['town', 'forest', 'sea', 'cave', 'mountain', 'meadow']
// Variants within a family change a few parameters (chosen by the server's look.music.variant).
// - autumn: maple woods; marimba arpeggio, brushes, slower and darker, like rustling leaves
// - bright: orchard hill; faster and brighter, marimba chords
// - station: Maple Bridge; town style with a station chime at the start of each phrase; the quarter
//   chooses the instrument (VOICES) without interrupting the tune
// - sprout: inside Sprout Bio; a light, clean electronic tune
export const VARIANTS = {
  autumn: { tune: 'autumn', bpm: 68, lead: 'keys', arp: 'nylon', perc: 'none', bright: 3000, swing: 0.14 },
  bright: { tune: 'orchard', bpm: 84, lead: 'nylon', arp: 'kalimba', perc: 'gentle', bright: 4200, swing: 0.12 },
  station: { tune: 'station', chime: [12, 16, 19, 24] },
  sprout: { tune: 'sprout' },
  // The old village in Red Rock Valley (villageSound in story_music.js), all from the region's own
  // tune:
  // - hearth: the village in the evening
  // - hearthSlow: the truth and the choice; the same melody slower and darker
  // - hush: the village vanishes; no music, only ambience
  hearth: { tune: 'hearth' },
  hearthSlow: { tune: 'hearth', bpm: 50, bright: 2400, send: 0.5 },
  hush: { hush: true },
  // Chapter 2
  // - dusk: Persimmon Lane; the town at dusk with long accordion-like notes and a low distant
  //   whistle now and then
  // - rails: wasteland by the railway; a gentle mountain variant with a clickety-clack rhythm
  dusk: { tune: 'dusk', bpm: 66, lead: 'strings', arp: 'nylon', perc: 'none', bright: 3000, swing: 0.14, whistle: [-5, -12] },
  rails: { bpm: 76, perc: 'rails', bright: 4400, swing: 0 },
  // Chapter 3
  // - deep: deep evergreen forest; low, slow, more reverb
  // - harp: heart of the old tree; plucked arpeggios as a harp motif, kept for the legend
  // - ruins: wind-worn stone circle; the town in an old mode with a flat second, and hand drum
  // - sandglass: corridor under the sand; the cave with longer echoes and fine chimes at the start
  //   of phrases
  deep: { bpm: 64, root: 62, bright: 2800, send: 0.5, perc: 'brush', swing: 0.1 },
  harp: { bpm: 72, lead: 'flute', arp: 'nylon', bright: 3800, send: 0.45, swing: 0.06 },
  ruins: { bpm: 74, scale: [0, 1, 5, 7, 8], perc: 'hand', bright: 3800, send: 0.4, swing: 0 },
  sandglass: { bpm: 62, send: 0.65, chime: [24, 22, 19, 17] },
  // Chapter 4
  // - harbor: old town of Fog Harbor; a minor folk song on nylon strings, with a distant tower
  //   clock at the start of phrases
  // - belfry: clock tower quarter; the mode of ruins, slower, more reverb, four strokes of the hour
  // - fogwood: woods outside the city; a foggy forest variant, lower and darker, with brushes
  // - fogDown: semitones to lower the tune on foggy days (when the scene has fog, see normalize /
  //   makeSong)
  harbor: { tune: 'harbor', bpm: 68, lead: 'nylon', arp: 'keys', perc: 'none', bright: 3000, send: 0.4, swing: 0.04, chime: [19, 24, 22, 15], fogDown: 3 },
  belfry: { bpm: 66, scale: [0, 1, 5, 7, 8], perc: 'hand', bright: 3400, send: 0.55, swing: 0, chime: [24, 19, 21, 14], fogDown: 2 },
  fogwood: { tune: 'fogwood', bpm: 60, root: 62, bright: 2400, send: 0.5, perc: 'none', swing: 0.08, fogDown: 2 },
  // Chapter 5
  // - thunder: Thunder Canyon; a mountain variant with a low drone, heavier hand drum, darker mode,
  //   and low bells like distant thunder at the start of phrases
  // - gale: cliff wind path; a mountain variant, faster, brighter, flute as wind, almost no swing
  // - industrial: yard of the abandoned lab; the uncanny sounds (detuned music box, glass) with
  //   dripping percussion
  // - thunderstorm: Thunder Canyon in a storm; thunder plus storm drums, with a roll of toms at the
  //   end of phrases
  // - bare: the lab's yard, main building and archive after the incident; the same tune, slower and
  //   lower, without drips
  thunder: { bpm: 72, root: 60, scale: [0, 2, 3, 7, 10], perc: 'hand', bright: 3600, send: 0.5, swing: 0, chime: [-12, -7, -12] },
  gale: { bpm: 90, lead: 'flute', bright: 5600, send: 0.45, swing: 0.02 },
  industrial: { tune: 'lab', bpm: 54, perc: 'drip', bright: 2600 },
  thunderstorm: { bpm: 80, root: 60, scale: [0, 2, 3, 7, 10], perc: 'storm', bright: 3400, send: 0.5, swing: 0, chime: [-12, -7, -12] },
  bare: { tune: 'lab', bpm: 46, root: 53, bright: 2200 },
}
// Story music of chapter 5: a variant of the region's music within the same family. regionId is a
// region or room id of regions.py, ch5 is trip.chapter5 from the server, sky the weather. The two
// rules are the rows with music in STORY_TRIGGERS (story_music.js); this keeps their original
// interface. Otherwise music is returned as it is (undefined in rooms, which play the indoor
// music).
export const CH5_LAB = ['lab_yard', 'room.lab_main', 'room.lab_archive']
export function chapterMusic(music, regionId, ch5, sky) {
  return variantFor(music, { scene: 'field', region: regionId, sky, trip: { chapter5: ch5 } })
}
export const MODES = ['title', 'field', 'indoor', 'battle', 'boss', 'result', 'fishing']
export const CUES = ['ui', 'confirm', 'back', 'menuOpen', 'menuClose', 'step', 'talk', 'throw', 'wobble',
  'caught', 'escaped', 'knockDown', 'getUp', 'card', 'signature', 'hit', 'victory', 'loss', 'levelUp',
  'evolve', 'evolveRise', 'evolveFanfare', 'coin', 'fishBite', 'fishNibble', 'fishSplash', 'reel', 'door', 'rustle', 'notice', 'error',
  // story and everyday life
  'itemGet', 'keyItem', 'questAccept', 'questComplete', 'badge', 'heal', 'shopBell', 'purchase', 'save',
  'jump', 'bump', 'splash', 'treeShake', 'rockSearch', 'encounter', 'pageTurn', 'bossIntro', 'legendIntro', 'episode',
  // Shipwreck Bay (bay.js)
  'beamCharge', 'beamFire', 'houseFall', 'dragonRoar', 'dragonPurr', 'ropeCut', 'cagePry', 'stoneShift',
  // riding (mounts.js)
  'mountUp', 'swim', 'mountHum', 'surge', 'hoof', 'neigh', 'whistle']
// Everything from itemGet on, for tests and the demo page.
export const NEW_CUES = CUES.slice(CUES.indexOf('itemGet'))
// Story moods. This is a warm game: when in doubt use warm, or none to keep the region's music.
// uncanny only frightens when it is rare.
// - warm: small favours, creatures, home, company
// - playful: pranks, hide-and-seek, chasing small footprints
// - mystery: following clues, not frightening
// - uncanny: something is really wrong (detuned music box, long silences)
// - tense: villains, fire, before a boss
// - sad: parting and loss, warm rather than bleak
// - heroic: before a big match
// - rival: rivals and companions, light
// - legend: awe, harp and bells
// - celebrate: quests and badges
// - night: a quiet night
export const MOODS = ['tense', 'mystery', 'sad', 'heroic', 'rival', 'legend', 'celebrate', 'night', 'warm', 'playful', 'uncanny']
// ambient beds
export const BEDS = ['waves', 'wind', 'birds', 'crickets', 'drips', 'fire', 'breeze', 'chatter', 'kitchen']

// Shortest interval between repeats of a sound (ms); 30 for the others.
const RATE = { step: 120, ui: 40, talk: 55, wobble: 180, hit: 45, reel: 70, coin: 45, rustle: 90, notice: 150, error: 120,
  itemGet: 300, keyItem: 800, questAccept: 1000, questComplete: 1500, badge: 3000, heal: 2000, shopBell: 400, purchase: 120,
  save: 60000, jump: 150, bump: 600, splash: 200, treeShake: 300, rockSearch: 300, encounter: 800, pageTurn: 80,
  bossIntro: 3000, legendIntro: 3000, episode: 1500,
  beamCharge: 1000, beamFire: 700, houseFall: 600, dragonRoar: 2000, dragonPurr: 900, ropeCut: 150, cagePry: 150, stoneShift: 150,
  mountUp: 300, swim: 260, mountHum: 1500, surge: 1500, hoof: 45, neigh: 900, whistle: 500 }
// Large sounds duck the music by themselves [amount, seconds].
const AUTO_DUCK = { signature: [0.55, 1.4], victory: [0.7, 2.6], loss: [0.7, 2.6], evolve: [0.7, 3.2], evolveRise: [0.6, 3.6], evolveFanfare: [0.8, 3.0],
  caught: [0.5, 1.6], levelUp: [0.45, 1.2], knockDown: [0.35, 1.0],
  itemGet: [0.4, 1.0], keyItem: [0.6, 1.8], questAccept: [0.45, 1.2], questComplete: [0.6, 2.0], badge: [0.8, 3.2],
  heal: [0.6, 2.2], encounter: [0.3, 0.6], bossIntro: [0.85, 2.4], legendIntro: [0.8, 3.0],
  dragonRoar: [0.6, 2.4], houseFall: [0.35, 1.0] }
// Priority for voice stealing: higher is stolen later.
const PRIORITY = { step: 0, ui: 0, talk: 0, rustle: 1, reel: 1, hit: 1, coin: 1, wobble: 2, card: 2,
  victory: 4, loss: 4, evolve: 4, evolveRise: 4, evolveFanfare: 4, caught: 4, signature: 3, levelUp: 3,
  bump: 0, pageTurn: 0, save: 1, splash: 1, treeShake: 1, rockSearch: 1, jump: 1, shopBell: 2, purchase: 2, itemGet: 3, encounter: 3,
  questAccept: 3, keyItem: 4, questComplete: 4, badge: 4, heal: 4, bossIntro: 4, legendIntro: 4, episode: 2,
  beamCharge: 2, beamFire: 3, houseFall: 3, dragonRoar: 4, dragonPurr: 2, ropeCut: 2, cagePry: 2, stoneShift: 2,
  mountUp: 1, swim: 0, mountHum: 2, surge: 2, hoof: 0, neigh: 2, whistle: 1 }
export const _tables = { RATE, AUTO_DUCK, PRIORITY, MAX_SFX }

// ---------- Helpers ----------
function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6d2b79f5) | 0
    let t = Math.imul(a ^ (a >>> 15), 1 | a)
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296
  }
}
function hash(...parts) {
  let h = 2166136261
  for (const ch of parts.join('|')) { h ^= ch.charCodeAt(0); h = Math.imul(h, 16777619) }
  return h >>> 0
}
const mtof = m => 440 * Math.pow(2, (m - 69) / 12)
const clamp = (v, a, b) => Math.min(b, Math.max(a, v))
const pick = (rng, arr) => arr[Math.floor(rng() * arr.length)]
const CHORD = { M: [0, 4, 7], m: [0, 3, 7], M7: [0, 4, 7, 11], m7: [0, 3, 7, 10], sus: [0, 5, 7], add9: [0, 4, 7, 14], 6: [0, 4, 7, 9], tri: [0, 6], cold: [0, 13] }

// ---------- Styles ----------
// root: MIDI key note; scale: scale of the melody; prog: sets of 4-bar chord progressions
// ([semitones from root, quality]); tune: a composed tune (key of TUNES), without which scale /
// prog generate one; lead2: lead instrument of the second round; pat: sixteen steps of the
// arpeggio; lead / arp / bass / pad: instruments, '' for none; perc: percussion style; send:
// reverb; bright: cutoff of the main filter. EERIE is shared by the uncanny mood and the lab's
// tune.
const EERIE = { bpm: 52, root: 57, lead: 'detuned', lead2: 'glassy', arp: '', bass: '', pad: 'glassy', perc: 'none', send: 0.75, bright: 5200, swing: 0, pat: '', eerie: true }
const STYLES = {
  // Regional families are warm by default: soft keys, nylon strings, woodwinds, round low pads,
  // gentle attacks. gain brings the tunes to similar loudness.
  town: { bpm: 78, root: 65, scale: [0, 2, 4, 7, 9], lead: 'keys', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'gentle', send: 0.24, bright: 3400, swing: 0.08,
    prog: [[[0, 'add9'], [9, 'm7'], [5, 'add9'], [7, 'M']], [[0, 'M'], [4, 'm7'], [5, 'add9'], [7, 'sus']], [[5, 'add9'], [7, 'M'], [4, 'm7'], [9, 'm7']], [[2, 'm7'], [7, 'M'], [0, 'add9'], [0, 'M']]] },
  forest: { bpm: 70, root: 65, scale: [0, 2, 4, 7, 9], lead: 'flute', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.32, bright: 3000, swing: 0.1,
    prog: [[[0, 'add9'], [10, 'M'], [5, 'add9'], [0, 'M']], [[0, 'add9'], [5, 'M'], [10, 'M'], [5, 'M']], [[9, 'm7'], [5, 'add9'], [0, 'M'], [10, 'M']]] },
  sea: { bpm: 70, root: 63, scale: [0, 2, 4, 7, 9], lead: 'kalimba', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.36, bright: 3200, swing: 0.12,
    prog: [[[0, 'add9'], [5, 'add9'], [9, 'm7'], [7, 'M']], [[0, 'add9'], [4, 'm7'], [5, 'add9'], [7, 'sus']], [[5, 'add9'], [4, 'm7'], [2, 'm7'], [7, 'sus']]] },
  cave: { bpm: 62, root: 60, scale: [0, 2, 4, 7, 9], lead: 'kalimba', arp: 'keys', bass: 'softBass', pad: 'soft', perc: 'drip', send: 0.5, bright: 2800, swing: 0,
    prog: [[[9, 'm7'], [5, 'add9'], [0, 'add9'], [7, 'sus']], [[5, 'add9'], [0, 'M'], [2, 'm7'], [7, 'M']], [[9, 'm7'], [4, 'm7'], [5, 'add9'], [0, 'M']]] },
  mountain: { bpm: 76, root: 62, scale: [0, 2, 5, 7, 9], lead: 'nylon', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'hand', send: 0.36, bright: 3400, swing: 0.05,
    prog: [[[0, 'sus'], [0, 'add9'], [7, 'sus'], [5, 'add9']], [[0, 'M'], [7, 'M'], [9, 'm7'], [5, 'add9']], [[5, 'add9'], [0, 'M'], [7, 'sus'], [0, 'M']]] },
  meadow: { bpm: 82, root: 60, scale: [0, 2, 4, 7, 9], lead: 'flute', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'gentle', send: 0.24, bright: 3600, swing: 0.12,
    prog: [[[0, 'add9'], [5, 'add9'], [9, 'm7'], [7, 'M']], [[0, 'add9'], [7, 'M'], [5, 'add9'], [5, 'M']], [[9, 'm7'], [5, 'add9'], [0, 'M'], [7, 'M']]] },
  indoor: { tune: 'indoor', bpm: 66, root: 65, lead: 'keys', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.22, bright: 2800, swing: 0.1 },
  title: { tune: 'title', bpm: 70, root: 60, lead: 'keys', lead2: 'strings', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.36, bright: 3200, swing: 0.06 },
  result: { tune: 'result', bpm: 90, root: 65, lead: 'keys', lead2: 'kalimba', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'gentle', send: 0.26, bright: 3800, swing: 0.08 },
  fishing: { tune: 'fishing', bpm: 58, root: 63, lead: 'nylon', lead2: 'flute', arp: 'kalimba', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.36, bright: 2800, swing: 0.14 },
  battle: { bpm: 128, root: 52, scale: [0, 3, 5, 7, 10], lead: 'square', arp: 'pluck', bass: 'pulseBass', pad: 'dark', perc: 'battle', send: 0.16, bright: 3200, swing: 0, fast: true,
    prog: [[[0, 'm'], [8, 'M'], [10, 'M'], [0, 'm']], [[0, 'm'], [5, 'm'], [10, 'M'], [7, 'M']], [[8, 'M'], [10, 'M'], [3, 'M'], [7, 'sus']]] },
  boss: { bpm: 140, root: 50, scale: [0, 1, 5, 7, 8], lead: 'square', arp: 'bell', bass: 'pulseBass', pad: 'dark', perc: 'boss', send: 0.2, bright: 2800, swing: 0, fast: true,
    prog: [[[0, 'm'], [1, 'M'], [0, 'm'], [8, 'M']], [[0, 'm'], [10, 'M'], [8, 'M'], [7, 'M']], [[5, 'm'], [1, 'M'], [7, 'M'], [7, 'M']]] },
  // ---- Story moods: the same instruments, each with its own mode, tempo and rhythm ----
  // Tense: phrygian with a flat second, a pulsing bass like a heartbeat, dark filter, low heartbeat
  // drum and small clicks.
  tense: { bpm: 104, root: 50, scale: [0, 1, 3, 7, 8], lead: 'pluck', arp: 'pluck', bass: 'pulseBass', pad: 'dark', perc: 'tense', send: 0.3, bright: 2400, swing: 0,
    prog: [[[0, 'm'], [1, 'M'], [0, 'm'], [1, 'M']], [[0, 'm'], [8, 'M'], [1, 'M'], [7, 'sus']]] },
  // Curious: dorian, short plucks like tiptoeing, soft key pads, a light tick. For clues, not
  // frightening.
  mystery: { tune: 'mystery', bpm: 76, root: 62, lead: 'pizz', lead2: 'keys', arp: 'keys', bass: 'softBass', pad: 'soft', perc: 'tick', send: 0.34, bright: 2800, swing: 0.1 },
  // Sad: slow strings carried by keys, resolving to major, no drums: sorrow, but warm.
  sad: { tune: 'sad', bpm: 54, root: 62, lead: 'strings', lead2: 'keys', arp: 'keys', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.42, bright: 2200, swing: 0, pat: '0...2...3...2...' },
  // Resolve: major, horn-like melody, sustained bass, a small march drum.
  heroic: { tune: 'heroic', bpm: 104, root: 55, lead: 'horn', arp: 'horn', bass: 'drone', pad: 'warm', perc: 'march', send: 0.28, bright: 3400, swing: 0, pat: '0.......1...2...' },
  // Companions: light major, dotted rhythm, plucks and marimba, swinging off-beats.
  rival: { tune: 'rival', bpm: 116, root: 62, lead: 'pluck', arp: 'marimba', bass: 'softBass', pad: 'soft', perc: 'rival', send: 0.2, bright: 5000, swing: 0.12 },
  // Legend: lydian, harp arpeggios and high bells, sustained bass, large reverb, chimes at the
  // start of phrases.
  legend: { tune: 'legend', bpm: 54, root: 60, lead: 'bell', arp: 'pluck', bass: 'drone', pad: 'glass', perc: 'none', send: 0.7, bright: 5200, swing: 0, chime: [24, 31, 28, 36], pat: '0.1.2...4.......' },
  // Celebration: bright major, glockenspiel melody, marimba, festive drums (kick, clap, shaker).
  celebrate: { tune: 'celebrate', bpm: 124, root: 65, lead: 'bell', arp: 'marimba', bass: 'softBass', pad: 'soft', perc: 'festival', send: 0.22, bright: 5600, swing: 0.06 },
  // Nocturne: slow, soft keys note by note, a warm pad.
  night: { tune: 'night', bpm: 50, root: 60, lead: 'keys', lead2: 'strings', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.44, bright: 1900, swing: 0, pat: '0.......2.......' },
  // Warm: soft keys sing a simple song over broken nylon chords with added ninths.
  warm: { tune: 'warm', bpm: 66, root: 63, lead: 'keys', lead2: 'strings', arp: 'nylon', bass: 'softBass', pad: 'soft', perc: 'none', send: 0.32, bright: 2800, swing: 0.06 },
  // Playful: tiptoeing plucks, a bass clarinet oom-pah, chromatic ornaments, minor that suddenly
  // winks in major; no long notes and no pad.
  playful: { tune: 'playful', bpm: 100, root: 60, lead: 'pizz', lead2: 'reed', arp: 'pizz', bass: 'oompah', pad: '', perc: 'tiptoe', send: 0.16, bright: 3800, swing: 0.3, pat: '' },
  // Uncanny: a detuned music box plays a few notes after long gaps and never resolves; glass tones
  // rise and vanish. No bass, arpeggio or drums; mostly silence.
  uncanny: { tune: 'uncanny', ...EERIE },
}

// ---------- Composed tunes ----------
// Original melodies written for this game. Four phrases each: A (stops halfway), A with ending E
// (comes home), B, A with E.
// - Melody: 8 cells per bar (eighths); 1-7 are degrees of the major scale, b / # alter, ' octave
//   up, "," octave down, - hold, . rest; bars are separated by a bar line.
// - Chords: one per bar, degree and quality (M is omitted); keys with e are the chords of the E
//   bars.
// - st: parameters laid over the style.
const TUNES = {
  // Tide Town: morning in a small seaside town
  tide: { a: "5---3-5-|6---5---|4-5-6-4-|5------.", ac: '1add9 6m7 4add9 5sus', e: "3-2-1--.", ec: '1add9', b: "6---1'-6-|5---3---|4-3-2-4-|5------.", bc: '4add9 1 2m7 5',
    st: { root: 65, bpm: 76, lead2: 'flute' } },
  // Windmill Meadow: wooden flute, wind in gusts
  windmill: { a: "3-5-5-6-|6-4-6---|5-3-1-3-|2------.", ac: '1add9 4add9 1 5', e: "1------.", ec: '1add9', b: "1'---6---|6-5-4-6-|5---3-5-|5------.", bc: '6m7 4add9 1 5sus',
    st: { root: 62, bpm: 84, lead: 'flute', lead2: 'keys' } },
  // Ranch: a lullaby for a lamb
  ranch: { a: "1-3-5---|6-5-4---|2-4-3-2-|3------.", ac: '1 4add9 5 1add9', e: "1------.", ec: '1add9', b: "4-6-1'---|5-3-5---|4-3-2-4-|5-4-2--.", bc: '4add9 1 2m7 5',
    st: { root: 60, bpm: 76, lead: 'nylon', lead2: 'flute', arp: 'kalimba' } },
  // Starfall Lake: wide and quiet, like stars falling into water
  starfall: { a: "5---2'---|7---5---|6-5-4-5-|3------.", ac: '1add9 3m7 4add9 1add9', e: "1------.", ec: '1add9', b: "1'---7-6-|5---3---|4-6-5-4-|5------.", bc: '6m7 3m7 4add9 5sus',
    st: { root: 63, bpm: 64, lead: 'keys', lead2: 'strings', pat: '0.1.2.3.4.3.2.1.' } },
  // White Sand Beach: a lazy kalimba
  sand: { a: "3-3-5---|2-2-5---|1-2-3-5-|6------.", ac: '1add9 5 6m7 4add9', e: "5-3-1--.", ec: '1add9', b: "6-6-5-4-|5---7---|1'-5-3-5-|6------.", bc: '4add9 5 1 6m7',
    st: { root: 65, bpm: 74, lead: 'kalimba', lead2: 'nylon', swing: 0.16 } },
  // Rocky shore: a nylon guitar facing the sea
  shore: { a: "1---5---|4-3-4-6-|3-5-6-5-|2------.", ac: '1add9 4add9 6m7 5sus', e: "1------.", ec: '1add9', b: "4-5-6---|5-4-2---|3-4-5-1'-|6------.", bc: '2m7 5 1 4add9',
    st: { root: 62, bpm: 68, lead: 'nylon', lead2: 'strings', arp: 'keys', pat: '0...2...3...2...' } },
  // Shipwreck Bay: an old sailor's humming, slower but still warm
  bay: { a: "3---5---|3---1---|6,-1-2-4-|3------.", ac: '1add9 6m7 4add9 1add9', e: "1------.", ec: '1add9', b: "4---6---|5---2---|3-5-7-5-|6------.", bc: '4add9 5 3m7 6m7',
    st: { root: 60, bpm: 62, lead: 'strings', lead2: 'nylon', arp: 'nylon' } },
  // Evergreen Forest: flute and plucks; the flat seventh is the colour of the woods
  evergreen: { a: "5-3-5-6-|b7-6-4---|6-5-4-6-|5------.", ac: '1add9 b7 4add9 1', e: "3-2-1--.", ec: '1add9', b: "1'---6---|5---3-5-|4-6-5-4-|2------.", bc: '4add9 1 2m7 5sus',
    st: { root: 65, bpm: 72, lead: 'flute', lead2: 'nylon' } },
  // Misty Pines by day: light on pine needles (nights use uncanny, see story_music.js)
  pines: { a: "3---2-1-|4---6---|5-3-2-3-|1------.", ac: '1add9 4add9 6m7 4add9', e: "1------.", ec: '1add9', b: "1'---6---|7---5---|6-4-5-6-|5------.", bc: '6m7 3m7 4add9 5sus',
    st: { root: 62, bpm: 64, lead: 'nylon', lead2: 'flute', arp: 'keys' } },
  // Moonview Cave: drops of water and kalimba
  moon: { a: "3---6---|6-4-1---|2-3-5---|5------.", ac: '6m7 4add9 1add9 5sus', e: "3------.", ec: '1add9', b: "6---4-6-|5---1---|2-4-6-4-|5------.", bc: '4add9 1add9 2m7 5',
    st: { root: 60, bpm: 60, pat: '0...2...1...3...' } },
  // North Wind mountain: high up with a far view
  wind: { a: "1-2-5---|5-4-2---|1-4-6-5-|5------.", ac: '1add9 5sus 4add9 1', e: "1------.", ec: '1add9', b: "6-1'-6---|6-5-4-1-|3-5-3-1-|2------.", bc: '6m7 4add9 1 5',
    st: { root: 62, bpm: 74, lead: 'flute', lead2: 'nylon' } },
  // Red Rock Valley: a village in the evening, someone baking bread
  hearth: { a: "1-1-3-5-|5-3-5---|6-6-5-4-|5------.", ac: '1add9 6m7 4add9 1', e: "3-2-1--.", ec: '1add9', b: "4-4-6-1'-|1'-5-3---|4-4-3-2-|2---5,--.", bc: '4add9 1 2m7 5',
    st: { root: 60, bpm: 78, lead: 'nylon', lead2: 'strings', arp: 'keys', perc: 'gentle', send: 0.26, swing: 0.12 } },
  indoor: { a: "3-5-1'---|6---4---|4-3-2-4-|5------.", ac: '1add9 4add9 2m7 5sus', e: "3------.", ec: '1add9', b: "1'-7-6---|5-3-5---|6-5-4-6-|5------.", bc: '6m7 3m7 4add9 1' },
  title: { a: "5,-1-3---|2---5---|3-2-1-3-|4---6--.", ac: '1add9 5 6m7 4add9', e: "1------.", ec: '1add9', b: "6---1'---|7-6-5---|5-3-2-3-|6------.", bc: '4add9 5 3m7 6m7' },
  result: { a: "5-6-5-3-|4-6-1'---|7-5-6-7-|1'------.", ac: '1add9 4add9 5 1', e: "1'------.", ec: '1add9', b: "1'-6-3---|4-6-5-4-|2-4-6-4-|5------.", bc: '6m7 4add9 2m7 5' },
  fishing: { a: "5---3---|5-----3-|6---4---|1------.", ac: '1add9 1add9 4add9 4add9', e: "3------.", ec: '1add9', b: "3---5---|4---2---|6-5-4-1-|2------.", bc: '6m7 2m7 4add9 5sus' },
  // ---- Variants for later chapters ----
  station: { a: "1-3-5-3-|5---7---|6-4-6-5-|5---2--.", ac: '1add9 3m7 4add9 5', e: "1------.", ec: '1add9', b: "3-6-1'---|1'-6-4---|5-3-5-1'-|5------.", bc: '6m7 4add9 1 5sus' },
  sprout: { a: "1.5.3.5.|6.5.3---|4.6.5.4.|5---2...", ac: '1add9 6m7 4add9 5sus', e: "1---....", ec: '1add9', b: "3.5.1'.5.|7.5.3---|2.4.6.4.|5---....", bc: '1add9 3m7 2m7 5',
    st: { root: 67, bpm: 92, lead: 'pluck', lead2: 'musicBox', arp: 'keys', pad: 'airy', perc: 'tick', bright: 4200, send: 0.2, swing: 0, pat: '0...1...2...1...' } },
  dusk: { a: "6---5-4-|5---3---|4-2-4-6-|5-3-1--.", ac: '4add9 1add9 2m7 6m7', e: "1------.", ec: '1add9', b: "1'---6---|7-5-2---|3---5-3-|1------.", bc: '4add9 5 1add9 1', st: { root: 62 } },
  autumn: { a: "3-6-5-3-|4---1---|3-2-1-3-|2------.", ac: '6m7 4add9 1add9 5', e: "1------.", ec: '1add9', b: "6-5-4-6-|5---3---|4-3-1-4-|5------.", bc: '4add9 1 4add9 5sus', st: { root: 64, lead2: 'flute' } },
  orchard: { a: "5-3-1-3-|4-6-4---|3-5-1'-5-|5-4-2--.", ac: '1add9 4add9 1 5', e: "1------.", ec: '1add9', b: "6-1'-6-4-|5-3-5---|2-4-6-4-|5------.", bc: '4add9 1 2m7 5', st: { root: 65, lead2: 'flute' } },
  harbor: { a: "6,-1-3---|5-3-2-3-|4-3-1-4-|3------.", ac: '6m7 3m7 4add9 1add9', e: "1------.", ec: '6m7', b: "6-5-4---|5-4-2---|3-5-3-1-|1------.", bc: '4add9 5 1 6m7', st: { root: 62, lead2: 'strings' } },
  fogwood: { a: "3-----1-|1---6,---|3---5-3-|2------.", ac: '6m7 4add9 6m7 5sus', e: "1------.", ec: '4add9', b: "4---6---|5---1---|4-3-1-4-|2------.", bc: '4add9 1add9 4add9 5sus', st: { lead2: 'nylon', arp: 'keys' } },
  // ---- Story moods ----
  warm: { a: "3-2-3-5-|6---5-4-|3---5-3-|2------.", ac: '1add9 4add9 6m7 5sus', e: "1------.", ec: '1add9', b: "4-6-1'---|7-5-3---|2-4-6-4-|5------.", bc: '4add9 3m7 2m7 5' },
  night: { a: "5-----3-|4------.|3---1---|2------.", ac: '1add9 4add9 1add9 5sus', e: "1------.", ec: '1add9', b: "1'------.|6---4---|4---2---|5------.", bc: '6m7 4add9 2m7 5' },
  sad: { a: "3---2-1-|1---6,---|1-2-3-5-|2------.", ac: '6m7 4add9 1add9 5sus', e: "1------.", ec: '1add9', b: "6---5-4-|5---3---|4-3-2-1-|7,------.", bc: '4add9 1add9 2m7 5' },
  mystery: { a: "6,-1.3-2.|#4---2-..|3-1.6,-1.|7,---....", ac: '6m7 2 6m7 3m7', e: "6,---....", ec: '6m7', b: "4-6.5-4.|3---5-..|4-2.4-6.|7---....", bc: '4add9 1 2m7 3m7' },
  heroic: { a: "1---5---|6-5-4-1-|2-4-5-7-|5------.", ac: '1 4 5 1', e: "1'------.", ec: '1', b: "6---1'---|1'-6-4---|5---3-5-|2------.", bc: '6m 4 1 5' },
  rival: { a: "1--35-3-|6--53-5-|4--56-4-|5-2-5--.", ac: '1 6m7 4 5', e: "1'------.", ec: '1', b: "6-6-5-6-|7--52---|5-5-3-5-|6------.", bc: '4 5 3m7 6m7' },
  legend: { a: "5---#4---|6---#4---|5---7---|2'------.", ac: '1add9 2 1add9 2', e: "1'------.", ec: '1add9', b: "3'---1'---|2'---6---|7---5---|5------.", bc: '6m7 2 3m7 1add9' },
  celebrate: { a: "5-5-6-5-|1'-6-4-6-|7-5-6-7-|1'---5--.", ac: '1 4 5 1', e: "1'------.", ec: '1', b: "6-6-1'-6-|5-3-5---|4-6-2'-6-|7-6-5--.", bc: '4 1 2m7 5' },
  // Playful: tiptoeing in minor; the E bars suddenly turn to major, like a wink
  playful: { a: "6,.1.3.#2.|3.1.6,...|4.2.#1.2.|3.#5,.3...", ac: '6m 6m 2m 3', e: "1.2.3.1'.", ec: '1', b: "4.6.1'.6.|5.#4.5.3.|6.#4.2.#4.|5.5,.5...", bc: '4 1 2 5' },
  // Uncanny: the music box starts a nursery song, gets a note wrong and stops. Tritone and flat
  // second never resolve
  uncanny: { a: "5'.3'.5'.3'.|b3'.......|6'.4'.b6'.4'.|#4'.......", ac: '1cold - 1tri -', e: "........", ec: '-', b: "........|1'.5.1'.#4.|b2'.......|........", bc: 'b2tri - 1cold -' },
  // Lab: the same sounds, lower, like a broken signal
  lab: { a: "1.1.1...|........|b2.......|1.1.#4...", ac: '1cold - 1tri -', e: "........", ec: '-', b: "b6,...1...|........|b3...b3.2.|........", bc: 'b2tri - 1cold -', st: { ...EERIE, root: 57, send: 0.5 } },
}
const DEGREE = [0, 2, 4, 5, 7, 9, 11]
const degree = d => DEGREE[d.at(-1) - 1] + (d[0] === 'b' ? -1 : d[0] === '#' ? 1 : 0)
// One bar of melody to [{ s step, x semitones from the root, len steps }].
function parseBar(text) {
  const out = []
  let s = 0
  for (const [tok, d, oct] of text.matchAll(/([b#]?[1-7])([',]*)|[-.]/g)) {
    if (d) out.push({ s, x: degree(d) + 12 * (oct.split("'").length - 1) - 12 * (oct.split(',').length - 1), len: 2 })
    else if (tok === '-' && out.length) out.at(-1).len += 2
    s += 2
  }
  if (s !== 16) throw new Error('bad bar: ' + text)
  return out
}
function parseChord(text) {
  if (text === '-') return null // no chord in this bar
  const [, d, q] = /^([b#]?[1-7])(\w*)$/.exec(text)
  return [degree(d), q || 'M']
}
// Expands into a section of 16 bars, A A' B A', each { notes, chord }.
const PARSED = {}
function tuneBars(name) {
  if (PARSED[name]) return PARSED[name]
  const t = TUNES[name]
  const part = (bars, chords) => bars.split('|').map((b, i) => ({ notes: parseBar(b), chord: parseChord(chords.split(' ')[i]) }))
  const a = part(t.a, t.ac), home = [...a.slice(0, 3), ...part(t.e, t.ec)], b = part(t.b, t.bc)
  return (PARSED[name] = [...a, ...home, ...b, ...home])
}
export const _tunes = { TUNES, tuneBars }

// The same tune on another instrument: the scene's voice takes effect at the next phrase (four
// bars) without restarting, and is not part of the scene key.
export const VOICES = {
  market: { lead: 'nylon', lead2: 'reed', arp: 'kalimba' },     // stalls around the maple bridge: plucks and accordion
  park: { lead: 'marimba', lead2: 'musicBox', arp: 'pizz' },    // the fair: marimba and music box
  modern: { lead: 'pluck', lead2: 'keys', arp: 'kalimba' },     // the new quarter: clean electronic plucks
}

// ---------- Pure functions: scenes and composition (no AudioContext, so node tests call them
// directly) ----------
// Ambient beds by family, day or night and weather (waves, wind, birds by day, crickets at night,
// drips in caves). Rain has its own layer.
export function ambientFor(mode, family, night, rainLevel, coast) {
  if (mode !== 'field' && mode !== 'fishing') return []
  const out = []
  if (family === 'sea' || coast || mode === 'fishing') out.push('waves')
  if (family === 'mountain') out.push('wind')
  if (family === 'cave') out.push('drips')
  if (!rainLevel && (family === 'forest' || family === 'meadow' || family === 'town')) out.push(night ? 'crickets' : 'birds')
  return out
}

// Normalises a scene. mood is the mood in effect after createStoryDirector, not scene.story itself:
// its hysteresis keeps the music from changing when a dialogue opens and closes.
export function normalize(scene, mood) {
  const s = scene || {}
  const mode = MODES.includes(s.mode) ? s.mode : 'field'
  let family = 'town', seedPart = 'x'
  if (typeof s.region === 'number' && Number.isFinite(s.region)) {
    family = REGION_FAMILY[s.region] || 'town'
    seedPart = String(s.region)
  } else if (FAMILIES.includes(s.region)) { family = s.region; seedPart = s.region }
  // Music given by the server comes first, so new regions need no index.
  if (s.music && FAMILIES.includes(s.music.family)) family = s.music.family
  const variant = s.music && Object.hasOwn(VARIANTS, s.music.variant) ? s.music.variant : ''
  const ambient = mode === 'field' || mode === 'fishing' || mode === 'indoor'
  const night = ambient && !!s.night
  const rainLevel = ambient ? (s.rain === 'storm' ? 2 : s.rain ? 1 : 0) : 0
  // A story mood overrides the region's music except in battle. A mood is the same tune everywhere
  // (fixed seed), so it is recognised at once.
  const story = mood && MOODS.includes(mood) && mode !== 'battle' && mode !== 'boss' ? mood : ''
  const styleName = story || (mode === 'field' ? family : mode)
  const fieldVariant = !story && mode === 'field' ? variant : ''
  // Foggy days lower the key, only for variants with fogDown.
  const fog = !!(fieldVariant && s.fog && VARIANTS[fieldVariant].fogDown)
  if (story) seedPart = 'story'
  // The scene key contains neither rain nor ambience, which only change their own layer without
  // restarting the melody. A mood's key has no mode either: going through a door during a story
  // keeps the music.
  const key = story ? ['story', story].join('|') : [mode, styleName, seedPart, night ? 'n' : 'd', fieldVariant, fog ? 'f' : ''].join('|')
  let beds = ambientFor(mode, family, night, rainLevel, !!s.coast)
  // Scenes with their own beds (the old village in Red Rock Valley falling silent) use those.
  if (Array.isArray(s.beds)) beds = s.beds.filter(b => BEDS.includes(b))
  // uncanny silences birds and crickets too; only wind is left
  if (story === 'uncanny' && beds.length) beds = ['wind', ...beds.filter(b => b === 'waves')]
  // less wind once the bridge on North Wind mountain is repaired
  if (s.calm) beds = beds.map(b => b === 'wind' ? 'breeze' : b)
  if (s.burning && (mode === 'field' || mode === 'fishing')) beds.push('fire')
  // Composed tunes: from mood, mode or variant first, then by index of the 12 original regions;
  // otherwise generated.
  const own = mode === 'field' && !story && !fieldVariant && typeof s.region === 'number' ? REGION_TUNE[s.region] : ''
  const tune = (fieldVariant && VARIANTS[fieldVariant].tune) || own || STYLES[styleName].tune || ''
  return { tune, mode, family, styleName, variant: fieldVariant, seedPart, night: story ? false : night, rainLevel, key, indoor: mode === 'indoor' || !!s.muffled, near: !!s.near, fog, story, beds, voice: !story && Object.hasOwn(VOICES, s.voice) ? s.voice : '' }
}

// Loudness correction per tune, measured by offline rendering: warm places sound equally loud,
// uncanny ones clearly softer.
const GAIN = {
  tide: 0.82, windmill: 0.71, ranch: 0.91, starfall: 0.81, sand: 0.91, shore: 0.91, bay: 0.82, evergreen: 0.72, pines: 0.89, moon: 0.97, wind: 0.74, hearth: 0.86,
  indoor: 0.83, title: 0.88, result: 0.95, autumn: 0.86, orchard: 0.81, station: 0.78, sprout: 0.8, dusk: 0.76, harbor: 0.88, fogwood: 0.75,
  deep: 1.2, harp: 0.8, ruins: 0.85, belfry: 0.8, sandglass: 1.15, gale: 1.3, thunderstorm: 1.1,
  warm: 0.83, night: 0.7, sad: 0.85, mystery: 0.95, playful: 1.6, tense: 1.25, legend: 0.95, rival: 1.05, celebrate: 1.05, uncanny: 0.5, lab: 0.5,
}

// Creates a song: seed decides motifs, sections and chords; it repeats only after 64 bars.
export function makeSong(sc) {
  const tune = TUNES[sc.tune]
  const base = { ...(STYLES[sc.styleName] || STYLES.town), ...(tune?.st || {}), ...(VARIANTS[sc.variant] || {}) }
  const seed = hash(sc.styleName + (sc.variant || ''), sc.seedPart)
  const rng = mulberry32(seed)
  const night = sc.night
  const transpose = sc.mode === 'field' && !sc.story && !tune ? Math.floor(rng() * 3) - 1 : 0 // regions of a family differ slightly in key
  const st = {
    ...base,
    root: base.root + transpose - (sc.fog ? base.fogDown || 0 : 0),
    bpm: Math.round(base.bpm * (night ? 0.88 : 1) * (tune ? 1 : 0.97 + rng() * 0.06)),
    density: (night ? 0.55 : 1) * (base.density || 1),
    bright: night ? Math.min(1700, base.bright) : base.bright,
    send: night ? base.send + 0.12 : base.send,
    percVol: night ? 0.45 : 1,
    gain: (GAIN[sc.tune || sc.variant || sc.styleName] || 1) * (night ? 0.72 : 1), // at night the same tune, softer
  }
  if (tune) return { ...blankSong(sc, st, seed), bars: tuneBars(sc.tune) }
  // Motifs: rhythm and melodic contour
  const motifs = []
  for (let m = 0; m < 8; m++) {
    const notes = []
    const grid = st.fast ? 1 : 2 // slow songs use a grid of eighths
    let deg = Math.floor(rng() * 4)
    for (let s = 0; s < 16; s += grid) {
      const strong = s % 4 === 0
      const p = (strong ? 0.75 : 0.35) * (m % 4 === 3 ? 0.6 : 1)
      if (s === 0 || rng() < p) {
        const r = rng()
        deg += r < 0.15 ? -2 : r < 0.45 ? -1 : r < 0.6 ? 0 : r < 0.9 ? 1 : 2
        deg = clamp(deg, -3, 7)
        notes.push({ s, deg, len: grid * (rng() < 0.3 ? 2 : 1), strong })
      }
    }
    // Each note lasts until the next one.
    for (let i = 0; i < notes.length; i++) {
      const next = notes[i + 1] ? notes[i + 1].s : 16
      notes[i].len = Math.max(notes[i].len, Math.min(next - notes[i].s, 6))
    }
    motifs.push(notes)
  }
  // 4 sections of 16 bars, each with its chords and combination of motifs
  const forms = [['A', 'A', 'B', 'A'], ['A', 'B', 'A', 'C'], ['A', 'B', 'C', 'B']]
  const form = pick(rng, forms)
  const sections = form.map((letter, i) => ({
    letter,
    prog: st.prog[(letter.charCodeAt(0) - 65 + Math.floor(rng() * st.prog.length)) % st.prog.length],
    motifSet: letter === 'A' ? [0, 1, 0, 2] : letter === 'B' ? [3, 4, 3, 5] : [6, 7, 6, 2],
    arp: rng() < 0.6 || i === 2,
    lead: !(i === 0 && rng() < 0.5) || !!sc.story, // sometimes the first section is accompaniment only, like an intro; story themes start with the melody
    density: [0.75, 1, 0.85, 1][i],
  }))
  return { ...blankSong(sc, st, seed), motifs, sections }
}
function blankSong(sc, st, seed) {
  return {
    sc, st, seed, motifs: null, sections: null, bars: null,
    out: null, filter: null, send: null,
    step: 0, bar: 0, next: 0, startAt: 0, events: null,
    stopAt: 0, done: false,
  }
}

// The 64 bars of a composed tune: 2 of intro, one round of the lead, one with another instrument, a
// quiet one (from phrase B on), 12 of closing and 2 of tail.
function tunePlace(cyc) {
  if (cyc < 2 || cyc >= 62) return { at: cyc % 2, lead: '' }
  const k = cyc - 2, round = Math.floor(k / 16)
  if (round === 3) return { at: (k + 4) % 16, lead: 'lead' } // A' B A'
  return { at: k % 16, lead: round === 1 ? 'lead2' : round === 2 && k % 16 < 8 ? '' : 'lead' }
}
function tuneEvents(song, barIndex, ev) {
  const { bars, sc } = song
  if (barIndex % 4 === 2 || song.voice == null) song.voice = sc.voice || '' // phrases start at bars with remainder 2
  const st = song.voice ? { ...song.st, ...VOICES[song.voice] } : song.st
  const cyc = barIndex % CYCLE_BARS
  const { at, lead } = tunePlace(cyc)
  const { notes, chord } = bars[at]
  const rng = mulberry32(hash(song.seed, cyc))
  const phraseBar = at % 4
  if (st.chime && at === 0) st.chime.forEach((x, i) => ev[i * 4].push({ inst: 'bell', midi: st.root + x, len: 6, vel: st.eerie ? 0.2 : 0.35 }))
  if (st.whistle && at % 8 === 2) st.whistle.forEach((x, i) => ev[i * 8].push({ inst: 'flute', midi: st.root + x, len: 7, vel: 0.18 }))
  if (chord) {
    const root = chord[0] > 6 ? chord[0] - 12 : chord[0]
    const tones = CHORD[chord[1]].map(x => x + root)
    // Pad: chord tones within an octave below the root, ninths above, to avoid mud.
    if (st.pad) ev[0].push({ inst: st.pad, notes: tones.map(x => st.root + (st.eerie ? x + 12 : x < -2 ? x : x - root >= 12 ? x - 12 : x - 12 + (x < -2 ? 12 : 0))), len: st.eerie ? 28 : 16, vel: 0.5 })
    const low = st.root - 24 + (root < -5 ? root + 12 : root)
    if (st.bass === 'drone') {
      if (phraseBar === 0) ev[0].push({ inst: 'drone', midi: st.root - 24, len: 64, vel: 0.5 })
      ev[0].push({ inst: 'softBass', midi: low, len: 8, vel: 0.5 })
    } else if (st.bass === 'oompah') {
      ev[0].push({ inst: 'reed', midi: low + 12, len: 1.5, vel: 0.8 })
      ev[8].push({ inst: 'reed', midi: low + 7, len: 1.5, vel: 0.65 })
      for (const s of [4, 12]) for (const x of tones.slice(1, 3)) ev[s].push({ inst: 'pizz', midi: st.root + x, len: 1, vel: 0.4 })
    } else if (st.bass) {
      ev[0].push({ inst: 'softBass', midi: low, len: 8, vel: 0.6 })
      if (!sc.night && phraseBar !== 3) ev[8].push({ inst: 'softBass', midi: low + 7, len: 7, vel: 0.4 })
    }
    // Arpeggio: fixed fingering from pat, as if played by two hands; only half of it at night.
    if (st.arp) {
      const arp = tones.map(x => st.root + x).sort((x, y) => x - y)
      arp.push(arp[0] + 12, arp[1] + 12)
      const pat = st.pat ?? '0...2.1.3...2...'
      for (let s = 0; s < 16; s++) {
        if (pat[s] === '.' || pat[s] == null || sc.night && s % 8) continue
        ev[s].push({ inst: st.arp, midi: arp[pat[s] % arp.length], len: 4, vel: (s ? 0.26 : 0.32) + rng() * 0.05 })
      }
    }
  }
  // Melody: exactly as written, with volume following beat and pitch slightly.
  if (lead) {
    const inst = st[lead] || st.lead
    for (const n of notes) ev[n.s].push({ inst, midi: st.root + n.x, len: n.len, vel: (n.s % 8 === 0 ? 0.8 : 0.68) + clamp(n.x, 0, 12) * 0.006 })
  }
  // Uncanny: now and then a distant glass tone in empty bars.
  if (st.eerie && !notes.length && rng() < 0.4) ev[8].push({ inst: 'glassy', notes: [st.root + pick(rng, [13, 18, 20])], len: 10, vel: 0.3 })
}

// Expands a bar into events for 16 steps.
export function barEvents(song, barIndex) {
  const ev = Array.from({ length: 16 }, () => [])
  if (song.st.hush) return ev
  const cyc = barIndex % CYCLE_BARS
  if (song.bars) {
    tuneEvents(song, barIndex, ev)
    drums(song, ev, mulberry32(hash(song.seed, cyc, 'd')), cyc % 4 === 1, song.st.density) // two bars of intro; phrases end at remainder 1
    return ev
  }
  const { st, sections, motifs } = song
  const sec = sections[Math.floor(cyc / 16)]
  const inSec = cyc % 16
  const phraseBar = inSec % 4
  const rng = mulberry32(hash(song.seed, cyc))
  const [chordRoot, quality] = sec.prog[phraseBar]
  const chord = CHORD[quality].map(x => x + chordRoot)
  const pcs = new Set(chord.map(x => ((x % 12) + 12) % 12))
  const density = st.density * sec.density
  const scale = st.scale, n = scale.length
  const degToMidi = (d, oct) => st.root + oct * 12 + scale[((d % n) + n) % n] + 12 * Math.floor(d / n)
  // approximate scale degree of the chord root
  let rootDeg = 0
  for (let d = 0; d < n; d++) if (Math.abs(scale[d] - (chordRoot % 12)) < Math.abs(scale[rootDeg] - (chordRoot % 12))) rootDeg = d
  const snap = m => { // strong beats move to the nearest chord tone
    for (const off of [0, 1, -1, 2, -2]) if (pcs.has((((m + off) % 12) + 12) % 12)) return m + off
    return m
  }

  // Station chime: four notes, one per beat, at the first bar of each phrase
  if (st.chime && phraseBar === 0 && inSec % 8 === 0)
    st.chime.forEach((x, i) => ev[i * 4].push({ inst: 'bell', midi: st.root + x, len: 6, vel: 0.5 }))

  // Distant whistle: two long low notes at the third bar of each phrase
  if (st.whistle && phraseBar === 2 && inSec % 8 === 2)
    st.whistle.forEach((x, i) => ev[i * 8].push({ inst: 'flute', midi: st.root + x, len: 7, vel: 0.22 }))

  // Pad: one chord per bar
  ev[0].push({ inst: st.pad, notes: chord.map(x => st.root - 12 + x + (x > 9 ? -12 : 0)), len: 16, vel: 0.5 })

  // Bass
  if (st.bass === 'pulseBass') {
    for (let s = 0; s < 16; s += 2) ev[s].push({ inst: 'pulseBass', midi: st.root - 24 + chordRoot + (s === 6 || s === 14 ? 12 : 0), len: 1.6, vel: s % 4 === 0 ? 0.9 : 0.6 })
  } else if (st.bass === 'drone') {
    if (phraseBar === 0) ev[0].push({ inst: 'drone', midi: st.root - 24, len: 64, vel: 0.5 })
    ev[0].push({ inst: 'softBass', midi: st.root - 24 + chordRoot, len: 8, vel: 0.5 })
  } else {
    ev[0].push({ inst: 'softBass', midi: st.root - 24 + chordRoot, len: 7, vel: 0.7 })
    if (rng() < 0.7 * density) ev[8].push({ inst: 'softBass', midi: st.root - 24 + chordRoot + 7, len: 6, vel: 0.5 })
    if (rng() < 0.25 * density) ev[14].push({ inst: 'softBass', midi: st.root - 24 + chordRoot + 12, len: 2, vel: 0.35 })
  }

  // Melody: motif and variation
  if (sec.lead && !(sc_isIntro(cyc) && song.sc.mode !== 'battle' && !song.sc.story)) {
    const motif = motifs[sec.motifSet[phraseBar]]
    const base = rootDeg + (sec.letter === 'B' ? 2 : 0)
    const octave = st.lead === 'musicBox' || st.lead === 'bell' ? 1 : 0
    motif.forEach((note, i) => {
      if (!note.strong && rng() > density) return // sparser at night and in quiet sections
      if (rng() < 0.12) return // a note is left out now and then, to sound less mechanical
      let deg = base + note.deg
      if (rng() < 0.18) deg += rng() < 0.5 ? 1 : -1 // variation
      let m = degToMidi(deg, octave)
      if (note.strong) m = snap(m)
      // Last bar of a phrase: the last note lands on the chord root and is held
      const last = phraseBar === 3 && i === motif.length - 1
      if (last) m = snap(degToMidi(rootDeg, octave))
      ev[note.s].push({ inst: st.lead, midi: m, len: last ? 16 - note.s : note.len, vel: note.strong ? 0.85 : 0.65 })
    })
  }

  // Arpeggio / second melody
  if (sec.arp && rng() < 0.85) {
    const tones = chord.map(x => st.root + x + (st.fast ? 0 : 12))
    tones.push(tones[0] + 12)
    const stepSize = st.fast ? 2 : (density < 0.8 ? 4 : 2)
    const up = rng() < 0.5
    let k = 0
    for (let s = 0; s < 16; s += stepSize) {
      if (!st.fast && rng() > 0.75 * density) { k++; continue }
      const idx = up ? k % tones.length : tones.length - 1 - (k % tones.length)
      ev[s].push({ inst: st.arp, midi: tones[idx], len: stepSize, vel: 0.35 })
      k++
    }
  }

  drums(song, ev, rng, phraseBar === 3, density)
  return ev
}

// Percussion; fill marks the last bar of a phrase.
function drums(song, ev, rng, fill, density) {
  const st = song.st
  const P = (s, inst, vel) => ev[s].push({ inst, vel: vel * st.percVol })
  switch (st.perc) {
    case 'gentle':
      // Warm regions: fingers tapping on a wooden box, hardly a drum
      P(0, 'thump', 0.5); P(8, 'thump', 0.3)
      if (!song.sc.night) P(12, 'brush', 0.2)
      break
    case 'tiptoe':
      // Tiptoe: wood block on off-beats, "tock, tock-tock" at the end of phrases
      P(4, 'wood', 0.34); P(12, 'wood', 0.3)
      if (fill) { P(10, 'wood', 0.26); P(14, 'rim', 0.4) }
      break
    case 'soft':
      P(0, 'kick', 0.55); if (rng() < 0.8) P(8, 'kick', 0.4)
      if (!song.sc.night) for (let s = 2; s < 16; s += 4) P(s, 'shaker', s % 8 === 2 ? 0.35 : 0.25)
      if (rng() < 0.5) P(12, 'rim', 0.3)
      break
    case 'wood':
      P(0, 'handDrum', 0.5)
      for (const s of [3, 6, 10, 13]) if (rng() < 0.6 * density) P(s, 'wood', 0.3)
      break
    case 'brush':
      P(0, 'kick', 0.4); P(4, 'brush', 0.35); P(12, 'brush', 0.35)
      if (rng() < 0.5) P(10, 'brush', 0.2)
      break
    case 'rails':
      // Wheels over rail joints: two short beats and a pause
      for (const s of [0, 3, 8, 11]) P(s, s % 8 === 0 ? 'rim' : 'wood', s % 8 === 0 ? 0.32 : 0.22)
      if (rng() < 0.4 * density) P(14, 'brush', 0.18)
      break
    case 'storm':
      // Storm drums: low kick and hand drum, with a roll of toms in the last bar like thunder
      P(0, 'kick', 0.7); P(6, 'handDrum', 0.4); P(8, 'kick', 0.55); P(14, 'handDrum', 0.35)
      if (rng() < 0.6 * density) P(11, 'handDrum', 0.3)
      if (fill) for (const s of [12, 13, 14, 15]) P(s, 'tom', 0.35 + (s - 12) * 0.08)
      break
    case 'drip':
      if (rng() < 0.6) P(Math.floor(rng() * 16), 'drip', 0.4)
      if (rng() < 0.3) P(Math.floor(rng() * 16), 'drip', 0.3)
      break
    case 'hand':
      for (const s of [0, 6, 8, 14]) if (s === 0 || rng() < 0.7 * density) P(s, 'handDrum', s === 0 ? 0.55 : 0.35)
      if (!song.sc.night) for (let s = 4; s < 16; s += 8) P(s, 'shaker', 0.25)
      break
    case 'battle':
      P(0, 'kick', 0.9); P(8, 'kick', 0.8); if (rng() < 0.5) P(10, 'kick', 0.5)
      P(4, 'snare', 0.6); P(12, 'snare', 0.65)
      for (let s = 0; s < 16; s += 2) P(s, 'hat', s % 4 === 2 ? 0.35 : 0.22)
      if (fill) for (const s of [13, 14, 15]) P(s, 'snare', 0.35 + (s - 13) * 0.1)
      break
    case 'tense':
      // Heartbeat: thump-thump and a pause; small clicks; toms at the end of phrases
      P(0, 'kick', 0.6); P(3, 'kick', 0.4); P(8, 'kick', 0.55); P(11, 'kick', 0.35)
      for (let s = 2; s < 16; s += 4) P(s, 'rim', 0.18)
      if (fill) for (const s of [13, 14, 15]) P(s, 'tom', 0.3 + (s - 13) * 0.08)
      break
    case 'tick':
      // Clock: a tick per beat, sometimes missing
      for (let s = 0; s < 16; s += 4) if (s === 0 || rng() < 0.8) P(s, 'rim', s === 0 ? 0.2 : 0.13)
      if (rng() < 0.4) P(Math.floor(rng() * 16), 'drip', 0.22)
      break
    case 'march':
      P(0, 'kick', 0.65); P(8, 'kick', 0.55)
      P(4, 'snare', 0.4); P(12, 'snare', 0.45); P(14, 'snare', 0.22); P(15, 'snare', 0.26)
      if (fill) for (const s of [9, 10, 11]) P(s, 'snare', 0.25)
      break
    case 'rival':
      P(0, 'kick', 0.55); P(6, 'kick', 0.35); P(8, 'kick', 0.45)
      P(4, 'rim', 0.3); P(12, 'rim', 0.32)
      for (let s = 2; s < 16; s += 4) P(s, 'shaker', 0.25)
      break
    case 'festival':
      P(0, 'kick', 0.65); P(8, 'kick', 0.6); if (rng() < 0.5) P(11, 'kick', 0.35)
      P(4, 'snare', 0.42); P(12, 'snare', 0.46)
      for (let s = 0; s < 16; s += 2) P(s, 'shaker', s % 4 === 2 ? 0.3 : 0.18)
      if (fill) for (const s of [13, 14, 15]) P(s, 'tom', 0.3)
      break
    case 'boss':
      for (const s of [0, 3, 8, 11]) P(s, 'kick', 0.85)
      P(12, 'snare', 0.65); if (rng() < 0.5) P(4, 'snare', 0.4)
      for (let s = 0; s < 16; s += 2) P(s, 'hat', 0.2)
      if (fill) for (const s of [12, 13, 14, 15]) P(s, 'tom', 0.5)
      break
    default: break
  }
}
// Where to resume: the start of the current phrase (4 bars), or the beginning before the first
// phrase.
const phraseStart = bar => (bar % CYCLE_BARS < 2 ? 0 : bar - ((bar % CYCLE_BARS) - 2) % 4)
function sc_isIntro(cyc) { return cyc < 2 } // two bars without melody start every loop, as an intro

// ---------- Story director: hysteresis of moods ----------
// Story points (dialogues, gym panels) open and close quickly, and following them directly would
// make the music flicker.
// - A new mood takes effect after being requested for enter ms, so a dialogue clicked away does not
//   change it.
// - After the request ends it holds for hold ms, which bridges paging and redrawn panels.
// - From one mood to another, the current one plays at least minPlay ms.
// - immediate (new region or mode) switches at once.
//
// The caller passes the clock in ms, so tests can fast-forward.
export function createStoryDirector({ enter = 450, hold = 4000, minPlay = 2500 } = {}) {
  let active = null, since = -1e12, pending = null, pendingSince = 0, lostAt = -1
  const set = (mood, t) => { active = mood; since = t; pending = null; lostAt = -1 }
  return {
    update(t, want, immediate) {
      want = want || null
      if (want === active) { pending = null; lostAt = -1; return active }
      if (immediate) { set(want, t); return active }
      if (!want) {
        pending = null
        if (lostAt < 0) lostAt = t
        if (t - lostAt >= hold) set(null, t)
        return active
      }
      if (pending !== want) { pending = want; pendingSince = t }
      if (t - pendingSince >= enter && (active === null || t - since >= minPlay)) set(want, t)
      return active
    },
    get active() { return active },
    reset() { set(null, -1e12) },
  }
}

// ---------- Pre-rendered buffers of ambient beds (computed once, looped) ----------
// Each function fills a Float32Array with values in -1..1; rng has a fixed seed, so results are
// deterministic.
export const BED_RENDER = {
  // Birds: a few chirps scattered over 7 s, each 2-5 quick upward glides.
  birds(d, sr, rng) {
    for (let k = 0; k < 6; k++) {
      let t0 = (0.3 + k * 1.1 + rng() * 0.6) * sr
      const n = 2 + Math.floor(rng() * 4), f0 = 2600 + rng() * 1600, up = 1.3 + rng() * 0.5
      for (let c = 0; c < n; c++) {
        const len = Math.floor((0.04 + rng() * 0.05) * sr)
        let ph = 0
        for (let i = 0; i < len && t0 + i < d.length; i++) {
          const x = i / len
          ph += 2 * Math.PI * f0 * (1 + (up - 1) * x) / sr
          d[Math.floor(t0) + i] += Math.sin(ph) * Math.sin(Math.PI * x) * 0.5
        }
        t0 += len + (0.03 + rng() * 0.06) * sr
      }
    }
  },
  // Crickets: two, with carriers at 4.4 and 5.1 kHz gated at 30 Hz, in groups of three or four.
  crickets(d, sr, rng) {
    for (const [f, gap, off] of [[4400, 0.48, 0.05], [5100, 0.61, 0.27]]) {
      for (let t = off; t < d.length / sr - 0.2; t += gap * (0.9 + rng() * 0.2)) {
        const pulses = 3 + Math.floor(rng() * 2)
        for (let p = 0; p < pulses; p++) {
          const a = Math.floor((t + p / 30) * sr), len = Math.floor(sr / 60)
          for (let i = 0; i < len && a + i < d.length; i++) d[a + i] += Math.sin(2 * Math.PI * f * (a + i) / sr) * Math.sin(Math.PI * i / len) * 0.35
        }
      }
    }
  },
  // Drips: a few short upward glides with two echoes each.
  drips(d, sr, rng) {
    for (let k = 0; k < 5; k++) {
      const t0 = (0.4 + k * 1.15 + rng() * 0.5) * sr, f0 = 1100 + rng() * 1000
      for (const [delay, amp] of [[0, 0.6], [0.19, 0.22], [0.38, 0.09]]) {
        const a = Math.floor(t0 + delay * sr), len = Math.floor(0.08 * sr)
        let ph = 0
        for (let i = 0; i < len && a + i < d.length; i++) {
          ph += 2 * Math.PI * f0 * (1 + i / len) / sr
          d[a + i] += Math.sin(ph) * Math.exp(-i / (0.015 * sr)) * amp
        }
      }
    }
  },
  // Fire: a low rumble below irregular crackles, now and then a loud one.
  fire(d, sr, rng) {
    let low = 0
    for (let i = 0; i < d.length; i++) { low += (rng() * 2 - 1 - low) * 0.02; d[i] += low * (1.5 + 0.6 * Math.sin(i / sr * 5.1) + 0.4 * Math.sin(i / sr * 13.7)) }
    for (let t = 0.03; t < d.length / sr - 0.06; t += 0.015 + rng() * rng() * 0.22) {
      const a = Math.floor(t * sr), big = rng() > 0.9, len = Math.floor((big ? 0.035 : 0.009) * sr), amp = big ? 0.75 : 0.12 + rng() * 0.35
      for (let i = 0; i < len && a + i < d.length; i++) d[a + i] += (rng() * 2 - 1) * Math.exp(-i / (len * 0.25)) * amp
    }
  },
  // Village voices: two or three people talking softly far away, recognisable as people but not as
  // words (low vowels, a few syllables per sentence, pauses between).
  chatter(d, sr, rng) {
    for (const [f0, off] of [[135, 0.2], [205, 1.9], [262, 3.6]]) {
      for (let t = off; t < d.length / sr - 1.4; t += 2.6 + rng() * 1.6) {
        const words = 3 + Math.floor(rng() * 5)
        for (let k = 0, at = t; k < words && at < d.length / sr - 0.3; k++) {
          const len = 0.1 + rng() * 0.12, f = f0 * (0.92 + rng() * 0.22), vowel = 420 + rng() * 480, a = Math.floor(at * sr), n = Math.floor(len * sr)
          let ph = 0
          for (let i = 0; i < n && a + i < d.length; i++) {
            ph += 2 * Math.PI * f * (1 - 0.08 * i / n) / sr
            let v = 0
            for (let h = 1; h < 7; h++) v += Math.sin(ph * h) / (1 + ((f * h - vowel) / 190) ** 2)
            d[a + i] += v * Math.sin(Math.PI * i / n) * 0.2
          }
          at += len + 0.03 + rng() * 0.07
        }
      }
    }
  },
  // Kitchen: a spoon tapping a pot two or three times, with crackling wood.
  kitchen(d, sr, rng) {
    for (let t = 0.3; t < d.length / sr - 0.6; t += 1.1 + rng() * 1.3) {
      const hits = 1 + Math.floor(rng() * 3), f = 1500 + rng() * 500
      for (let k = 0; k < hits; k++) {
        const a = Math.floor((t + k * 0.17) * sr), amp = 0.32 * (1 - k * 0.22)
        for (let i = 0; i < 0.3 * sr && a + i < d.length; i++) {
          const s = i / sr
          d[a + i] += (Math.sin(2 * Math.PI * f * s) + 0.6 * Math.sin(2 * Math.PI * f * 1.52 * s) + 0.35 * Math.sin(2 * Math.PI * f * 2.43 * s)) * Math.exp(-s * 24) * amp
        }
      }
    }
    for (let t = 0.05; t < d.length / sr - 0.05; t += 0.06 + rng() * 0.3) {
      const a = Math.floor(t * sr), amp = 0.05 + rng() * 0.16
      for (let i = 0; i < 0.006 * sr && a + i < d.length; i++) d[a + i] += (rng() * 2 - 1) * Math.exp(-i / (0.0015 * sr)) * amp
    }
  },
  // Raindrops: many very short high dots, cheaper than one oscillator per drop.
  drops(d, sr, rng) {
    for (let t = 0.02; t < d.length / sr - 0.05; t += 0.03 + rng() * 0.12) {
      const a = Math.floor(t * sr), len = Math.floor(0.03 * sr), f = 1800 + rng() * 2600, amp = 0.15 + rng() * 0.35
      for (let i = 0; i < len && a + i < d.length; i++) d[a + i] += Math.sin(2 * Math.PI * f * (1 + i / len) * i / sr) * Math.exp(-i / (0.006 * sr)) * amp
    }
  },
}
export const BED_SECONDS = { birds: 7.3, crickets: 2.9, drips: 6.1, drops: 3.7, fire: 5.3, chatter: 9.7, kitchen: 7.9 }

// ---------- Storage (every access in try/catch) ----------
function load(prefix, key, fallback) {
  try {
    const raw = globalThis.localStorage?.getItem(prefix + key)
    if (raw == null) return fallback
    const v = JSON.parse(raw)
    return typeof v === typeof fallback ? v : fallback
  } catch { return fallback }
}
function save(prefix, key, value) {
  try { globalThis.localStorage?.setItem(prefix + key, JSON.stringify(value)) } catch { /* private mode or quota exceeded: ignore */ }
}

/* createAudio(opts)
     role      'primary' | 'secondary' (default primary); secondary plays effects only, no music
     stereo    pan for two players: primary left, secondary right; default true for secondary, false for primary
     prefix    localStorage prefix, default 'summer.audio.'
     meter     true adds an analyser, and stats() returns the current peak
     now       injected clock in ms for rate limits and story hysteresis; default performance.now
     context   an existing AudioContext / OfflineAudioContext (offline render tests, together with _pump)
     story     parameters of the story director { enter, hold, minPlay } in ms, see createStoryDirector
     maxSfx    most effect groups at once, default 12 (24 for a couch host that plays both seats) */
export function createAudio(opts = {}) {
  const role = opts.role === 'secondary' ? 'secondary' : 'primary'
  const stereo = opts.stereo ?? role === 'secondary'
  const prefix = opts.prefix || PREFIX_DEFAULT
  const now = opts.now || (() => (globalThis.performance ? performance.now() : Date.now()))
  const maxSfx = opts.maxSfx || MAX_SFX
  const doc = globalThis.document

  let enabled = load(prefix, 'enabled', true)
  const vol = {
    master: clamp(load(prefix, 'master', 0.7), 0, 1),
    music: clamp(load(prefix, 'music', 0.35), 0, 1),
    sfx: clamp(load(prefix, 'sfx', 1), 0, 1),
  }

  let ambient = null // ambient volume; follows the effects until set

  let ctx = null
  let nodes = null // fixed bus nodes
  let noise = null // pre-rendered noise { white, pink }
  let timer = null
  let destroyed = false
  let hiddenSuspended = false
  const songs = [] // songs playing or fading out
  const places = new Map() // scene key to the last phrase, resumed within three minutes
  let wantScene = null // wanted scene, remembered while locked
  let sceneKey = ''
  let rain = null // rain layer
  let rainWant = 0 // 0 none, 1 light rain, 2 thunderstorm
  let rainIndoor = false
  let stormNear = false // Raikou is in this region: thunder is nearer
  const groups = [] // active effect groups
  const lastPlayed = Object.create(null)
  const live = { music: 0, sfx: 0, ambient: 0 }
  let totalPlayed = 0, stolen = 0, limited = 0
  const director = createStoryDirector(opts.story)
  let appliedMood = null // mood used by the current scene key
  let baseKey = '' // scene key without mood; when it changes (new region or mode), the mood follows at once
  const beds = new Map() // beds playing now: name to { g, srcs, all }
  const bedBufs = Object.create(null) // pre-rendered bed buffers, created on demand
  let gestures = false

  // ---------- Building the graph ----------
  function build() {
    if (opts.context) ctx = opts.context
    else {
      const AC = globalThis.AudioContext || globalThis.webkitAudioContext
      if (!AC) return false
      // old WebKit's webkitAudioContext rejects constructor options
      try { ctx = new AC({ latencyHint: 'interactive' }) } catch { ctx = new AC() }
    }
    const master = ctx.createGain()
    const comp = ctx.createDynamicsCompressor()
    comp.threshold.value = -16; comp.knee.value = 12; comp.ratio.value = 4
    comp.attack.value = 0.006; comp.release.value = 0.25
    const limiter = ctx.createDynamicsCompressor()
    limiter.threshold.value = -3; limiter.knee.value = 0; limiter.ratio.value = 20
    limiter.attack.value = 0.002; limiter.release.value = 0.1
    master.connect(comp).connect(limiter)
    let out = limiter
    let meter = null
    if (opts.meter) {
      meter = ctx.createAnalyser(); meter.fftSize = 2048
      limiter.connect(meter)
    }
    out.connect(ctx.destination)

    const music = ctx.createGain() // music volume
    const duck = ctx.createGain() // ducking
    music.connect(duck).connect(master)
    const sfx = ctx.createGain()
    let sfxOut = sfx
    if (stereo && ctx.createStereoPanner) {
      const pan = ctx.createStereoPanner()
      pan.pan.value = role === 'secondary' ? 0.65 : -0.65
      sfx.connect(pan); sfxOut = pan
    }
    sfxOut.connect(master)
    // Ambient bus: waves, wind, birds, crickets, drips and rain. Follows the effect volume, not the
    // music's, and closes with the master when muted.
    const amb = ctx.createGain()
    amb.connect(master)

    // pre-rendered noise, only once
    const len = ctx.sampleRate * 2
    const white = ctx.createBuffer(1, len, ctx.sampleRate)
    const pink = ctx.createBuffer(1, len, ctx.sampleRate)
    const w = white.getChannelData(0), p = pink.getChannelData(0)
    let b0 = 0, b1 = 0, b2 = 0
    const rng = mulberry32(12345)
    for (let i = 0; i < len; i++) {
      const r = rng() * 2 - 1
      w[i] = r
      b0 = 0.99765 * b0 + r * 0.099046
      b1 = 0.963 * b1 + r * 0.2965164
      b2 = 0.57 * b2 + r * 1.0526913
      p[i] = (b0 + b1 + b2 + r * 0.1848) * 0.2
    }
    noise = { white, pink }

    // Reverb: one decaying noise impulse response; all voices share a convolver
    const reverb = ctx.createConvolver()
    const irLen = Math.floor(ctx.sampleRate * 2.2)
    const ir = ctx.createBuffer(2, irLen, ctx.sampleRate)
    for (let c = 0; c < 2; c++) {
      const d = ir.getChannelData(c)
      for (let i = 0; i < irLen; i++) d[i] = (rng() * 2 - 1) * Math.pow(1 - i / irLen, 3.2)
    }
    reverb.buffer = ir
    const reverbOut = ctx.createGain(); reverbOut.gain.value = 0.5
    reverb.connect(reverbOut).connect(duck) // reverb mainly serves the music and ducks with it
    const sfxSend = ctx.createGain(); sfxSend.gain.value = 0.12
    sfx.connect(sfxSend).connect(reverb)

    nodes = { master, comp, limiter, music, duck, sfx, amb, reverb, meter }
    applyVolumes(true)
    return true
  }

  function applyVolumes(instant) {
    if (!nodes) return
    const t = ctx.currentTime
    const set = (param, v) => {
      param.cancelScheduledValues(t)
      if (instant) param.setValueAtTime(v, t)
      else { param.setValueAtTime(param.value, t); param.setTargetAtTime(v, t, 0.03) }
    }
    set(nodes.master.gain, enabled ? vol.master : 0)
    // the music has an internal gain of about 2.6, so the default 0.35 is not too quiet in the game
    set(nodes.music.gain, vol.music * 2.6)
    set(nodes.sfx.gain, vol.sfx)
    set(nodes.amb.gain, ambient ?? vol.sfx)
  }
  function resumeCtx() {
    if (!ctx || !ctx.resume || opts.context) return Promise.resolve()
    try { return ctx.resume() || Promise.resolve() } catch { return Promise.resolve() }
  }
  // WebKit / Safari: resume only counts inside a user gesture, and on iOS a phone call sets the
  // state to interrupted. After unlocking, light gesture listeners resume again whenever the state
  // is not running. A touch pointerdown is not a gesture in WebKit, hence touchend / click as well.
  function onGesture() {
    if (!ctx || !enabled || destroyed || hiddenSuspended || (doc && doc.hidden)) return
    if (ctx.state !== 'running' && ctx.state !== 'closed') resumeCtx().catch?.(() => {})
  }
  function listenGestures() {
    if (gestures || !doc || opts.context) return
    gestures = true
    for (const type of ['touchend', 'pointerup', 'click', 'keydown']) doc.addEventListener(type, onGesture, { capture: true, passive: true })
  }

  // ---------- Voices (nodes) ----------
  // A voice is a group of nodes with one lifetime: all sources stop at the same moment, then
  // everything is disconnected and the count goes down.
  function voice(kind, srcs, all, stopAt, group) {
    live[kind]++
    let done = false
    const finish = () => {
      if (done) return
      done = true
      live[kind]--
      for (const n of all) { try { n.disconnect() } catch { /* already disconnected */ } }
      if (group) group.release(v)
    }
    const v = { srcs, finish }
    for (const s of srcs) { try { s.stop(stopAt) } catch { /* ignore */ } }
    srcs[0].onended = finish
    return v
  }

  function osc(type, f, t) {
    const o = ctx.createOscillator()
    o.type = type
    o.frequency.setValueAtTime(f, t)
    o.start(t)
    return o
  }
  function noiseSrc(buf, t) {
    const s = ctx.createBufferSource()
    s.buffer = noise[buf] || noise.white
    s.loop = true
    s.start(t, Math.random() * 1.5)
    return s
  }
  // Envelope: attack a, peak, exponential decay until dur
  function env(g, t, a, peak, dur) {
    g.gain.setValueAtTime(0.0001, t)
    g.gain.linearRampToValueAtTime(peak, t + a)
    g.gain.exponentialRampToValueAtTime(0.0001, t + Math.max(a + 0.01, dur))
  }

  // ---------- Effect groups ----------
  function newGroup(cue, priority, gainValue, pan) {
    // Over the limit: steal the oldest of the lowest priority
    while (groups.length >= maxSfx) {
      let victim = 0
      for (let i = 1; i < groups.length; i++) {
        if (groups[i].priority < groups[victim].priority) victim = i
      }
      groups[victim].kill()
      stolen++
    }
    const t0 = ctx.currentTime
    const out = ctx.createGain()
    out.gain.value = gainValue
    let tail = out
    let panner = null
    if (pan && ctx.createStereoPanner) {
      panner = ctx.createStereoPanner(); panner.pan.value = clamp(pan, -1, 1)
      out.connect(panner); tail = panner
    }
    tail.connect(nodes.sfx)
    const g = {
      cue, priority, out, voices: new Set(), dead: false,
      release(v) {
        g.voices.delete(v)
        if (!g.voices.size) g.close()
      },
      close() {
        if (g.closed) return
        g.closed = true
        try { out.disconnect() } catch { /* ignore */ }
        if (panner) { try { panner.disconnect() } catch { /* ignore */ } }
        const i = groups.indexOf(g)
        if (i >= 0) groups.splice(i, 1)
      },
      kill() {
        // stolen: fade out quickly, then stop all sources
        const t = ctx.currentTime
        out.gain.cancelScheduledValues(t)
        out.gain.setValueAtTime(out.gain.value, t)
        out.gain.linearRampToValueAtTime(0, t + 0.015)
        for (const v of g.voices) for (const s of v.srcs) { try { s.stop(t + 0.02) } catch { /* ignore */ } }
        const i = groups.indexOf(g)
        if (i >= 0) groups.splice(i, 1)
        if (!g.voices.size) g.close()
      },
    }
    groups.push(g)
    return { g, t0 }
  }

  // A single note of an effect: glide f to f2, optional filter
  function tone(G, o) {
    const t = G.t0 + (o.t || 0) + (G.delay || 0)
    const dur = o.dur || 0.1
    const s = osc(o.type || 'sine', o.f * G.pitch, t)
    if (o.f2) s.frequency.exponentialRampToValueAtTime(Math.max(20, o.f2 * G.pitch), t + (o.glide || dur))
    if (o.detune) s.detune.value = o.detune
    const g = ctx.createGain()
    env(g, t, o.a ?? 0.004, o.vol ?? 0.2, dur)
    const all = [s, g]
    let head = s
    if (o.filter) {
      const f = ctx.createBiquadFilter()
      f.type = o.filter.type || 'lowpass'
      f.frequency.setValueAtTime(o.filter.f, t)
      if (o.filter.f2) f.frequency.exponentialRampToValueAtTime(o.filter.f2, t + dur)
      f.Q.value = o.filter.q ?? 0.7
      head.connect(f); head = f; all.push(f)
    }
    head.connect(g).connect(G.g.out)
    G.g.voices.add(voice('sfx', [s], all, t + dur + 0.05, G.g))
  }
  function hiss(G, o) {
    const t = G.t0 + (o.t || 0) + (G.delay || 0)
    const dur = o.dur || 0.1
    const s = noiseSrc(o.buf || 'white', t)
    const f = ctx.createBiquadFilter()
    f.type = o.type || 'bandpass'
    f.frequency.setValueAtTime(o.f || 2000, t)
    if (o.f2) f.frequency.exponentialRampToValueAtTime(o.f2, t + dur)
    f.Q.value = o.q ?? 1
    const g = ctx.createGain()
    env(g, t, o.a ?? 0.003, o.vol ?? 0.2, dur)
    s.connect(f).connect(g).connect(G.g.out)
    G.g.voices.add(voice('sfx', [s], [s, f, g], t + dur + 0.05, G.g))
  }
  const arp = (G, notes, step, o) => notes.forEach((m, i) => tone(G, { ...o, f: mtof(m), t: (o.t || 0) + i * step }))

  // Recipes of all effects. G has t0, pitch (factor), delay and opts.
  const RECIPES = {
    ui: G => tone(G, { type: 'triangle', f: 1320, dur: 0.035, vol: 0.07 }),
    confirm: G => { tone(G, { type: 'triangle', f: 880, dur: 0.07, vol: 0.12 }); tone(G, { type: 'triangle', f: 1320, t: 0.06, dur: 0.12, vol: 0.12 }) },
    back: G => { tone(G, { type: 'triangle', f: 880, dur: 0.06, vol: 0.1 }); tone(G, { type: 'triangle', f: 587, t: 0.055, dur: 0.1, vol: 0.1 }) },
    menuOpen: G => { arp(G, [76, 81, 88], 0.035, { type: 'sine', dur: 0.12, vol: 0.09 }); hiss(G, { f: 3000, f2: 6000, dur: 0.12, vol: 0.03, q: 0.8 }) },
    menuClose: G => { arp(G, [88, 81, 76], 0.035, { type: 'sine', dur: 0.1, vol: 0.08 }); hiss(G, { f: 5000, f2: 2500, dur: 0.1, vol: 0.025, q: 0.8 }) },
    step: G => {
      // surfaces: grass, sand, stone, wood, water
      const surf = G.opts.surface || 'grass'
      const j = 0.85 + Math.random() * 0.3
      if (surf === 'stone') { hiss(G, { type: 'bandpass', f: 1800 * j, dur: 0.04, vol: 0.06, q: 2 }); tone(G, { f: 180 * j, f2: 120, dur: 0.05, vol: 0.05 }) }
      else if (surf === 'wood') { tone(G, { type: 'triangle', f: 260 * j, f2: 180, dur: 0.06, vol: 0.08 }); hiss(G, { f: 1200, dur: 0.03, vol: 0.03 }) }
      else if (surf === 'sand') hiss(G, { type: 'lowpass', f: 1400 * j, dur: 0.07, vol: 0.07, buf: 'pink' })
      else if (surf === 'bridge') {
        // wooden bridge: the hollow knock of a plank with a little resonance
        tone(G, { type: 'triangle', f: 210 * j, f2: 150, dur: 0.08, vol: 0.08 })
        hiss(G, { type: 'bandpass', f: 420 * j, dur: 0.07, vol: 0.05, q: 4, buf: 'pink' })
      }
      else if (surf === 'water') { hiss(G, { type: 'bandpass', f: 900 * j, f2: 2500, dur: 0.09, vol: 0.06, q: 1.5 }); tone(G, { f: 500 * j, f2: 900, dur: 0.05, vol: 0.03 }) }
      else hiss(G, { type: 'bandpass', f: 2600 * j, dur: 0.05, vol: 0.05, q: 1.2 })
    },
    talk: G => {
      // Dialogue blip: opts.voice is person (square wave), creature (chirping glide) or narrator
      // (soft tap); opts.pitch may shift it by semitones to tell characters apart.
      const notes = [0, 2, 4, 7, 9]
      const m = 72 + notes[Math.floor(Math.random() * notes.length)]
      const v = G.opts.voice
      if (v === 'creature') tone(G, { type: 'sine', f: mtof(m + 5), f2: mtof(m + 12), dur: 0.09, vol: 0.07 })
      else if (v === 'narrator') tone(G, { type: 'triangle', f: mtof(m - 12), dur: 0.05, vol: 0.04, filter: { f: 1600 } })
      else tone(G, { type: 'square', f: mtof(m), dur: 0.04, vol: 0.035, filter: { f: 2400 } })
    },
    throw: G => {
      hiss(G, { type: 'bandpass', f: 600, f2: 3500, dur: 0.32, vol: 0.14, q: 1.4, a: 0.05 })
      tone(G, { type: 'triangle', f: 300, f2: 900, dur: 0.28, vol: 0.06, a: 0.02 })
    },
    wobble: G => {
      // ball wobble: opts.index (1-3) raises the pitch each time for suspense
      const k = 1 + (G.opts.index || 1) * 0.06
      tone(G, { type: 'triangle', f: 1500 * k, dur: 0.025, vol: 0.07 })
      tone(G, { type: 'sine', f: 330 * k, f2: 220 * k, dur: 0.16, vol: 0.12, t: 0.02 })
      tone(G, { type: 'triangle', f: 1300 * k, dur: 0.025, vol: 0.05, t: 0.16 })
    },
    caught: G => {
      tone(G, { type: 'triangle', f: 1800, dur: 0.03, vol: 0.1 })
      arp(G, [72, 76, 79, 84], 0.085, { type: 'triangle', dur: 0.3, vol: 0.12, t: 0.08 })
      arp(G, [91, 96, 100], 0.06, { type: 'sine', dur: 0.4, vol: 0.04, t: 0.42 })
    },
    escaped: G => {
      hiss(G, { type: 'highpass', f: 2500, dur: 0.08, vol: 0.12 })
      tone(G, { type: 'triangle', f: 700, f2: 260, dur: 0.3, vol: 0.12, t: 0.02 })
      tone(G, { type: 'sine', f: 520, f2: 200, dur: 0.25, vol: 0.06, t: 0.12 })
    },
    knockDown: G => {
      tone(G, { type: 'sine', f: 130, f2: 45, dur: 0.35, vol: 0.32 })
      hiss(G, { type: 'lowpass', f: 900, dur: 0.18, vol: 0.14, buf: 'pink' })
      arp(G, [79, 76, 72], 0.12, { type: 'sine', dur: 0.4, vol: 0.05, t: 0.25 })
    },
    getUp: G => {
      tone(G, { type: 'triangle', f: 400, f2: 1100, dur: 0.14, vol: 0.1 })
      for (let i = 0; i < 4; i++) hiss(G, { type: 'bandpass', f: 1800 + i * 200, dur: 0.04, vol: 0.05, t: 0.15 + i * 0.08 * (1 - i * 0.12) })
    },
    card: G => {
      hiss(G, { type: 'highpass', f: 2500, f2: 6000, dur: 0.09, vol: 0.08, a: 0.01 })
      tone(G, { type: 'triangle', f: 1046, dur: 0.06, vol: 0.06, t: 0.06 })
    },
    signature: G => {
      hiss(G, { type: 'bandpass', f: 400, f2: 4000, dur: 0.6, vol: 0.12, q: 2, a: 0.25 })
      tone(G, { type: 'sawtooth', f: 110, f2: 440, dur: 0.6, vol: 0.06, a: 0.2, filter: { f: 600, f2: 3000 } })
      arp(G, [72, 76, 79, 83, 86], 0.03, { type: 'triangle', dur: 0.8, vol: 0.06, t: 0.55 })
      tone(G, { type: 'sine', f: 70, f2: 40, dur: 0.5, vol: 0.25, t: 0.55 })
    },
    hit: G => {
      // opts.strength 0-1: force
      const s = clamp(G.opts.strength ?? 0.6, 0, 1)
      hiss(G, { type: 'bandpass', f: 1200 + s * 1500, dur: 0.08 + s * 0.06, vol: 0.1 + s * 0.1, q: 0.9 })
      tone(G, { type: 'sine', f: 160, f2: 55, dur: 0.12 + s * 0.08, vol: 0.18 + s * 0.15 })
    },
    victory: G => {
      arp(G, [67, 72, 76], 0.11, { type: 'triangle', dur: 0.18, vol: 0.12 })
      tone(G, { type: 'triangle', f: mtof(79), dur: 0.9, vol: 0.13, t: 0.33 })
      arp(G, [60, 64, 67, 72], 0, { type: 'sine', dur: 1.3, vol: 0.05, t: 0.33, a: 0.05 })
      arp(G, [84, 88, 91], 0.07, { type: 'sine', dur: 0.6, vol: 0.035, t: 0.6 })
    },
    loss: G => {
      arp(G, [67, 63, 60, 55], 0.32, { type: 'triangle', dur: 0.6, vol: 0.09, a: 0.02 })
      arp(G, [48, 51, 55], 0, { type: 'sine', dur: 1.8, vol: 0.05, t: 0.9, a: 0.2 })
    },
    levelUp: G => {
      arp(G, [72, 76, 79, 84, 88], 0.06, { type: 'square', dur: 0.14, vol: 0.05, filter: { f: 3500 } })
      tone(G, { type: 'triangle', f: mtof(91), dur: 0.5, vol: 0.08, t: 0.3 })
    },
    evolve: G => {
      tone(G, { type: 'sawtooth', f: 220, f2: 880, dur: 1.8, glide: 1.6, vol: 0.05, a: 0.6, filter: { f: 500, f2: 4000 } })
      hiss(G, { type: 'bandpass', f: 800, f2: 6000, dur: 1.8, vol: 0.06, q: 3, a: 0.8 })
      arp(G, [72, 76, 79, 84, 88, 91, 96], 0.09, { type: 'triangle', dur: 0.7, vol: 0.06, t: 1.5 })
      arp(G, [60, 67, 72, 76], 0, { type: 'sine', dur: 1.6, vol: 0.05, t: 2.1, a: 0.05 })
    },
    // Evolution (ceremony.js): rising tones of light during the change, a bright fanfare at the
    // reveal.
    evolveRise: G => {
      tone(G, { type: 'sawtooth', f: 196, f2: 784, dur: 3.4, glide: 3.2, vol: 0.045, a: 0.9, filter: { f: 400, f2: 3600 } })
      tone(G, { type: 'triangle', f: 294, f2: 1175, dur: 3.4, glide: 3.2, vol: 0.035, a: 1.2 })
      hiss(G, { type: 'bandpass', f: 600, f2: 7000, dur: 3.4, vol: 0.05, q: 4, a: 2.4 })
      for (let i = 0; i < 10; i++) tone(G, { type: 'sine', f: mtof(84 + (i % 5) * 2), dur: 0.12, vol: 0.03, t: 0.6 + i * 0.27 * (1 - i * 0.05) })
    },
    evolveFanfare: G => {
      tone(G, { type: 'sine', f: 90, f2: 45, dur: 0.6, vol: 0.28 })
      hiss(G, { type: 'highpass', f: 3000, dur: 0.5, vol: 0.08 })
      arp(G, [65, 69, 72], 0.1, { type: 'square', dur: 0.16, vol: 0.045, filter: { f: 3200 }, t: 0.05 })
      arp(G, [70, 74, 77], 0.1, { type: 'square', dur: 0.16, vol: 0.045, filter: { f: 3200 }, t: 0.4 })
      tone(G, { type: 'triangle', f: mtof(81), dur: 1.4, vol: 0.12, t: 0.75 })
      arp(G, [53, 60, 65, 69, 72], 0, { type: 'sine', dur: 2.0, vol: 0.045, t: 0.75, a: 0.06 })
      arp(G, [89, 93, 96, 101], 0.08, { type: 'sine', dur: 0.7, vol: 0.03, t: 1.0 })
    },
    coin: G => { tone(G, { type: 'triangle', f: mtof(83), dur: 0.07, vol: 0.1 }); tone(G, { type: 'triangle', f: mtof(88), dur: 0.28, vol: 0.1, t: 0.07 }) },
    fishBite: G => {
      tone(G, { type: 'sine', f: 900, f2: 200, dur: 0.12, vol: 0.14 })
      hiss(G, { type: 'bandpass', f: 1200, f2: 600, dur: 0.25, vol: 0.12, q: 0.8 })
      tone(G, { type: 'triangle', f: 910, dur: 0.12, vol: 0.1, t: 0.2 })
      tone(G, { type: 'triangle', f: 1220, dur: 0.16, vol: 0.1, t: 0.33 })
    },
    // False bite: the float dips with a soft tick. A real bite (fishBite) is much louder.
    fishNibble: G => { tone(G, { type: 'sine', f: 620, f2: 520, dur: 0.07, vol: 0.06 }) },
    // Landed: a splash and a rising signal.
    fishSplash: G => {
      hiss(G, { type: 'bandpass', f: 900, f2: 2400, dur: 0.45, vol: 0.16, q: 0.6 })
      arp(G, [72, 76, 79, 84], 0.07, { type: 'triangle', dur: 0.16, vol: 0.08, t: 0.2 })
    },
    reel: G => { for (let i = 0; i < 5; i++) hiss(G, { type: 'bandpass', f: 3200, dur: 0.02, vol: 0.08, q: 4, t: i * 0.045 }) },
    door: G => {
      tone(G, { type: 'triangle', f: 150, f2: 110, dur: 0.12, vol: 0.18, filter: { f: 700 } })
      hiss(G, { type: 'lowpass', f: 600, dur: 0.1, vol: 0.08, buf: 'pink' })
      tone(G, { type: 'sawtooth', f: 320, f2: 420, dur: 0.35, vol: 0.025, t: 0.08, a: 0.08, filter: { type: 'bandpass', f: 900, q: 6 } })
    },
    rustle: G => {
      for (let i = 0; i < 4; i++) hiss(G, { type: 'bandpass', f: 2200 + Math.random() * 1800, dur: 0.09, vol: 0.06, q: 0.9, t: i * 0.07 + Math.random() * 0.02 })
    },
    notice: G => { tone(G, { type: 'triangle', f: 988, dur: 0.07, vol: 0.12 }); tone(G, { type: 'triangle', f: 1480, dur: 0.16, vol: 0.12, t: 0.08 }) },
    error: G => { tone(G, { type: 'square', f: 196, dur: 0.09, vol: 0.06, filter: { f: 900 } }); tone(G, { type: 'square', f: 185, dur: 0.14, vol: 0.06, t: 0.11, filter: { f: 900 } }) },
    // ---- Story and everyday life ----
    // Item received: three rising notes with a sparkle
    itemGet: G => {
      arp(G, [76, 79, 84], 0.07, { type: 'square', dur: 0.12, vol: 0.05, filter: { f: 3200 } })
      tone(G, { type: 'triangle', f: mtof(88), dur: 0.45, vol: 0.09, t: 0.21 })
      arp(G, [96, 100], 0.05, { type: 'sine', dur: 0.25, vol: 0.03, t: 0.28 })
    },
    // Key item: a small complete fanfare with a chord under the last long note
    keyItem: G => {
      arp(G, [67, 72, 76, 79], 0.1, { type: 'square', dur: 0.14, vol: 0.05, filter: { f: 3000 } })
      tone(G, { type: 'triangle', f: mtof(84), dur: 1.2, vol: 0.11, t: 0.42 })
      tone(G, { type: 'triangle', f: mtof(86), dur: 0.08, vol: 0.05, t: 0.9 })
      arp(G, [60, 67, 72, 76], 0, { type: 'sine', dur: 1.4, vol: 0.04, t: 0.42, a: 0.05 })
      arp(G, [91, 96, 100, 103], 0.06, { type: 'sine', dur: 0.4, vol: 0.025, t: 0.6 })
    },
    // Quest accepted: two steps up, the second on the fifth
    questAccept: G => {
      tone(G, { type: 'triangle', f: mtof(67), dur: 0.12, vol: 0.11 })
      tone(G, { type: 'triangle', f: mtof(74), dur: 0.5, vol: 0.12, t: 0.12 })
      arp(G, [55, 62, 67], 0, { type: 'sine', dur: 0.6, vol: 0.04, t: 0.12, a: 0.03 })
      hiss(G, { type: 'highpass', f: 5000, dur: 0.12, vol: 0.03, t: 0.12 })
    },
    // Quest complete: three rising arpeggios ending on the tonic chord
    questComplete: G => {
      arp(G, [72, 76, 79], 0.08, { type: 'triangle', dur: 0.16, vol: 0.1 })
      arp(G, [77, 81, 84], 0.08, { type: 'triangle', dur: 0.16, vol: 0.1, t: 0.3 })
      tone(G, { type: 'triangle', f: mtof(84), dur: 1.1, vol: 0.12, t: 0.6 })
      arp(G, [60, 64, 67, 72], 0, { type: 'sine', dur: 1.3, vol: 0.045, t: 0.6, a: 0.05 })
      arp(G, [88, 91, 96], 0.07, { type: 'sine', dur: 0.5, vol: 0.03, t: 0.8 })
    },
    // Badge: a low hit, two brass-like arpeggios, a long tonic chord and sparkles
    badge: G => {
      tone(G, { type: 'sine', f: 85, f2: 42, dur: 0.7, vol: 0.3 })
      hiss(G, { type: 'highpass', f: 2500, dur: 0.5, vol: 0.07 })
      arp(G, [60, 64, 67, 72], 0.09, { type: 'sawtooth', dur: 0.18, vol: 0.035, filter: { f: 2400 }, t: 0.05 })
      arp(G, [65, 69, 72, 77], 0.09, { type: 'sawtooth', dur: 0.18, vol: 0.035, filter: { f: 2600 }, t: 0.45 })
      tone(G, { type: 'triangle', f: mtof(84), dur: 1.8, vol: 0.12, t: 0.85 })
      arp(G, [60, 67, 72, 76, 79], 0, { type: 'sine', dur: 2.0, vol: 0.04, t: 0.85, a: 0.06 })
      for (let i = 0; i < 6; i++) tone(G, { type: 'sine', f: mtof(91 + (i % 3) * 5), dur: 0.2, vol: 0.025, t: 1.0 + i * 0.12 })
    },
    // Title card on entering a map: three marimba-like notes upwards, the last with a warm chord.
    // Soft, no ducking.
    episode: G => {
      arp(G, [67, 72, 76], 0.13, { type: 'triangle', dur: 0.26, vol: 0.055 })
      tone(G, { type: 'sine', f: mtof(79), dur: 1.0, vol: 0.06, t: 0.42 })
      arp(G, [60, 64, 67], 0, { type: 'sine', dur: 1.2, vol: 0.022, t: 0.42, a: 0.05 })
    },
    // Rest / healing: a few bars of a music box lullaby
    heal: G => {
      arp(G, [72, 76, 79, 84, 79, 84, 88], 0.16, { type: 'sine', dur: 0.5, vol: 0.07 })
      arp(G, [60, 64, 67], 0, { type: 'sine', dur: 1.2, vol: 0.035, t: 1.12, a: 0.1 })
      tone(G, { type: 'sine', f: mtof(91), dur: 0.9, vol: 0.04, t: 1.12 })
    },
    // Shop bell: two slightly dissonant strokes
    shopBell: G => {
      for (const [f, t] of [[1568, 0], [2093, 0.11]]) {
        tone(G, { type: 'sine', f, dur: 0.7, vol: 0.07, t })
        tone(G, { type: 'sine', f: f * 2.76, dur: 0.25, vol: 0.02, t })
      }
    },
    // Purchase: coins dropping into a box
    purchase: G => {
      hiss(G, { type: 'bandpass', f: 3500, dur: 0.03, vol: 0.08, q: 3 })
      tone(G, { type: 'triangle', f: mtof(88), dur: 0.08, vol: 0.09, t: 0.04 })
      tone(G, { type: 'triangle', f: mtof(93), dur: 0.3, vol: 0.09, t: 0.11 })
    },
    // Save: two very soft notes
    save: G => { tone(G, { type: 'sine', f: mtof(84), dur: 0.12, vol: 0.035 }); tone(G, { type: 'sine', f: mtof(91), dur: 0.22, vol: 0.03, t: 0.09 }) },
    // Jump: a rising boing and a dull landing (no ledges in the field use it yet)
    jump: G => {
      tone(G, { type: 'triangle', f: 280, f2: 820, dur: 0.16, vol: 0.08 })
      tone(G, { type: 'sine', f: 130, f2: 70, dur: 0.1, vol: 0.12, t: 0.24 })
      hiss(G, { type: 'lowpass', f: 900, dur: 0.06, vol: 0.05, t: 0.24, buf: 'pink' })
    },
    // Bump into a wall: a short thud
    bump: G => {
      tone(G, { type: 'sine', f: 140, f2: 62, dur: 0.14, vol: 0.2 })
      hiss(G, { type: 'lowpass', f: 700, dur: 0.07, vol: 0.07, buf: 'pink' })
    },
    // Splash: rising noise and a plop
    splash: G => {
      hiss(G, { type: 'bandpass', f: 700, f2: 2600, dur: 0.35, vol: 0.13, q: 0.7, a: 0.01 })
      tone(G, { type: 'sine', f: 620, f2: 190, dur: 0.14, vol: 0.08 })
      for (let i = 0; i < 3; i++) tone(G, { type: 'sine', f: 1400 + i * 500, f2: 2600, dur: 0.04, vol: 0.025, t: 0.12 + i * 0.07 })
    },
    // Riding: getting on (a light jump, a soft landing), reversed for getting off
    mountUp: (G, o = {}) => {
      tone(G, { type: 'triangle', f: o.off ? 420 : 300, f2: o.off ? 300 : 520, dur: 0.14, vol: 0.07 })
      tone(G, { type: 'sine', f: 170, f2: 90, dur: 0.16, vol: 0.13, t: o.off ? 0.3 : 0.4 })
      hiss(G, { type: 'lowpass', f: 900, dur: 0.16, vol: 0.05, buf: 'pink', t: o.off ? 0.3 : 0.4 })
    },
    // Swimming strokes: soft water; Gyarados lower and wider
    swim: (G, o = {}) => {
      const w = o.heavy ? 0.7 : 1
      hiss(G, { type: 'bandpass', f: 620 * w, f2: 1500 * w, dur: 0.5, vol: 0.1, q: 0.6, a: 0.12, buf: 'pink' })
      hiss(G, { type: 'lowpass', f: 420 * w, dur: 0.4, vol: 0.06, a: 0.1, t: 0.12, buf: 'pink' })
    },
    // Lapras humming: two or three round long notes; shorter and brighter when petted
    mountHum: (G, o = {}) => {
      const notes = o.deep ? [41, 45] : o.bright ? [76, 81] : [69, 73, 76]
      notes.forEach((n, i) => {
        const f = 440 * 2 ** ((n - 69) / 12), t = i * (o.bright ? 0.16 : 0.34)
        tone(G, { type: 'sine', f: f * 0.985, f2: f, dur: o.bright ? 0.34 : 0.62, vol: 0.06, a: 0.09, t })
        tone(G, { type: 'triangle', f: f * 2, dur: o.bright ? 0.26 : 0.5, vol: 0.012, a: 0.1, t })
      })
    },
    // Gyarados surging: a low swell followed by spray
    surge: G => {
      tone(G, { type: 'sine', f: 95, f2: 58, dur: 0.7, vol: 0.14, a: 0.06 })
      hiss(G, { type: 'lowpass', f: 700, f2: 1900, dur: 0.8, vol: 0.13, a: 0.14, buf: 'pink' })
      hiss(G, { type: 'bandpass', f: 2600, f2: 1600, dur: 0.6, vol: 0.05, q: 0.6, t: 0.35 })
    },
    // Hooves: a short clop, crisp on roads, dull on grass, soft on sand and snow, hollow on wooden
    // bridges, a little wet in rain; landings are heavier
    hoof: (G, o = {}) => {
      const [f, bright, wet] = { road: [210, 1500, 0], grass: [135, 620, 0], soft: [110, 480, 0], wood: [185, 900, 0], wet: [140, 900, 1] }[o.ground] || [140, 700, 0]
      const v = (o.accent ? 1.25 : 1) * (o.heavy ? 1.7 : 1), p = 0.94 + Math.random() * 0.12
      tone(G, { type: 'sine', f: f * p, f2: f * 0.5, dur: o.heavy ? 0.13 : 0.07, vol: 0.13 * v })
      hiss(G, { type: 'bandpass', f: bright * p, dur: 0.035, vol: 0.07 * v, q: 1.1 })
      if (o.ground === 'wood') tone(G, { type: 'triangle', f: 320 * p, f2: 250, dur: 0.06, vol: 0.05 * v })
      if (wet) hiss(G, { type: 'highpass', f: 2400, dur: 0.07, vol: 0.03, t: 0.02 })
    },
    // Neigh: a trembling fall; soft is the snort when petted
    neigh: (G, o = {}) => {
      if (o.soft) { for (let i = 0; i < 5; i++) hiss(G, { type: 'lowpass', f: 520 - i * 50, dur: 0.05, vol: 0.07 - i * 0.008, t: i * 0.055, buf: 'pink' }); return tone(G, { type: 'triangle', f: 190, f2: 150, dur: 0.26, vol: 0.035, a: 0.04 }) }
      for (let i = 0; i < 9; i++) {
        const f = 980 - i * 62 + (i % 2 ? 90 : -40)
        tone(G, { type: 'sawtooth', f, f2: f * 0.92, dur: 0.085, vol: 0.028 * (1 - i / 14), a: 0.012, t: i * 0.068 })
        tone(G, { type: 'triangle', f: f * 0.5, f2: f * 0.47, dur: 0.085, vol: 0.05 * (1 - i / 14), a: 0.012, t: i * 0.068 })
      }
      hiss(G, { type: 'bandpass', f: 1500, f2: 700, dur: 0.6, vol: 0.03, q: 0.8, a: 0.05, buf: 'pink' })
    },
    // Whistle to call it: two notes, the second rising
    whistle: G => {
      tone(G, { type: 'sine', f: 1250, f2: 1500, dur: 0.13, vol: 0.055, a: 0.02 })
      tone(G, { type: 'sine', f: 1400, f2: 2050, dur: 0.24, vol: 0.06, a: 0.02, t: 0.18 })
    },
    // Shaking a tree: a longer, lower rustle and a thud on the trunk
    treeShake: G => {
      tone(G, { type: 'sine', f: 160, f2: 110, dur: 0.1, vol: 0.09 })
      for (let i = 0; i < 6; i++) hiss(G, { type: 'bandpass', f: 1500 + (i % 3) * 600, dur: 0.12, vol: 0.055, q: 0.8, t: 0.03 + i * 0.07 })
    },
    // Turning a rock: two scrapes and a knock
    rockSearch: G => {
      hiss(G, { type: 'bandpass', f: 1700, f2: 1200, dur: 0.12, vol: 0.07, q: 2 })
      hiss(G, { type: 'bandpass', f: 1400, f2: 900, dur: 0.1, vol: 0.06, q: 2, t: 0.14 })
      tone(G, { type: 'triangle', f: 820, f2: 600, dur: 0.05, vol: 0.07, t: 0.26 })
    },
    // A wild creature attacks: two rising warning notes
    encounter: G => {
      hiss(G, { type: 'highpass', f: 3000, dur: 0.06, vol: 0.08 })
      tone(G, { type: 'square', f: mtof(84), dur: 0.07, vol: 0.06, filter: { f: 3500 } })
      tone(G, { type: 'square', f: mtof(91), f2: mtof(96), dur: 0.2, vol: 0.06, t: 0.08, filter: { f: 4000 } })
    },
    // Turning a page
    pageTurn: G => {
      hiss(G, { type: 'highpass', f: 1800, f2: 5500, dur: 0.11, vol: 0.05, a: 0.03 })
      tone(G, { type: 'triangle', f: 1900, dur: 0.02, vol: 0.02, t: 0.1 })
    },
    // Boss or gym opening: opts.chapter (0-5) changes key and rhythm, opts.kind is 'gym' (bright,
    // rising) or 'boss' (low). About 2 s.
    bossIntro: G => {
      const ch = clamp(G.opts.chapter | 0, 0, 5)
      const gym = G.opts.kind === 'gym'
      const root = [50, 52, 55, 49, 47, 45][ch] + (gym ? 5 : 0)
      const shape = gym ? [[0, 4, 7], [2, 7, 11], [4, 7, 12]][ch % 3] : [[0, 1, 7], [0, 3, 6], [0, 1, 5]][ch % 3]
      tone(G, { type: 'sine', f: mtof(root - 12), f2: mtof(root - 24), dur: 0.8, vol: 0.22 })
      hiss(G, { type: 'lowpass', f: 1200, f2: 300, dur: 0.6, vol: 0.06, buf: 'pink' })
      // tremolo strings: filtered sawtooth with quickly pulsing volume
      tone(G, { type: 'sawtooth', f: mtof(root), dur: 1.2, vol: 0.028, a: 0.3, filter: { f: 500, f2: 2200 }, t: 0.1 })
      tone(G, { type: 'sawtooth', f: mtof(root + 7), dur: 1.2, vol: 0.02, a: 0.3, filter: { f: 500, f2: 2200 }, t: 0.1 })
      // Three accents and a long note. The last hit stays at 1.32 s for all chapters: where it met
      // the end of the strings, Chrome sometimes produced a single-sample spike (peak 0.9).
      shape.forEach((x, i) => tone(G, { type: 'square', f: mtof(root + 12 + x), dur: 0.12, vol: 0.045, filter: { f: 2600 }, t: 0.9 + i * (0.12 + ch * 0.01) }))
      tone(G, { type: 'square', f: mtof(root + 12 + shape[2] + (gym ? 5 : 1)), dur: 0.7, vol: 0.045, filter: { f: 2200, f2: 900 }, t: 1.32 })
      tone(G, { type: 'sine', f: 90, f2: 40, dur: 0.6, vol: 0.2, t: 1.32 })
      hiss(G, { type: 'highpass', f: 4000, dur: 0.25, vol: 0.04, t: 1.32 })
    },
    // Hyper Beam: a rising hum while charging, then a thick bright burst of noise
    beamCharge: G => {
      tone(G, { type: 'sawtooth', f: 70, f2: 420, dur: 1.6, vol: 0.05, a: 0.5, filter: { f: 300, f2: 2600 } })
      tone(G, { type: 'sine', f: 300, f2: 1500, dur: 1.6, vol: 0.05, a: 0.7 })
      for (let i = 0; i < 7; i++) tone(G, { type: 'triangle', f: 900 + i * 210, f2: 1300 + i * 260, dur: 0.12, vol: 0.022, t: 0.35 + i * (0.2 - i * 0.012) })
    },
    beamFire: G => {
      hiss(G, { type: 'bandpass', f: 900, f2: 420, dur: 1.35, vol: 0.2, q: 0.6, a: 0.02 })
      hiss(G, { type: 'highpass', f: 3800, dur: 0.9, vol: 0.05, a: 0.01 })
      tone(G, { type: 'sawtooth', f: 190, f2: 84, dur: 1.3, vol: 0.09, a: 0.01, filter: { f: 1500, f2: 500 } })
      tone(G, { type: 'sine', f: 88, f2: 40, dur: 1.2, vol: 0.2 })
    },
    // A roof collapses: a thud, then falling wood
    houseFall: G => {
      tone(G, { type: 'sine', f: 110, f2: 34, dur: 0.7, vol: 0.28 })
      hiss(G, { type: 'lowpass', f: 1500, f2: 260, dur: 0.9, vol: 0.2, buf: 'pink' })
      for (let i = 0; i < 6; i++) tone(G, { type: 'triangle', f: 340 - i * 28 + (i % 2) * 90, f2: 150, dur: 0.07, vol: 0.06, t: 0.18 + i * 0.09 + (i % 3) * 0.02 })
    },
    // Gyarados' cry: rises first, then falls for a long time
    dragonRoar: G => {
      tone(G, { type: 'sawtooth', f: 150, f2: 330, dur: 0.5, vol: 0.08, a: 0.12, filter: { f: 700, f2: 1700, q: 2 } })
      tone(G, { type: 'sawtooth', f: 330, f2: 118, dur: 1.7, vol: 0.1, a: 0.1, t: 0.4, filter: { f: 1700, f2: 480, q: 2 } })
      tone(G, { type: 'sawtooth', f: 334, f2: 121, dur: 1.7, vol: 0.06, a: 0.1, t: 0.4, detune: 14, filter: { f: 1300, f2: 420, q: 2 } })
      hiss(G, { type: 'bandpass', f: 900, f2: 380, dur: 1.9, vol: 0.07, q: 0.9, a: 0.3, t: 0.1 })
    },
    dragonPurr: G => {
      for (let i = 0; i < 3; i++) tone(G, { type: 'sine', f: 196 + i * 40, f2: 262 + i * 40, dur: 0.24, vol: 0.09, a: 0.05, t: i * 0.2 })
      hiss(G, { type: 'bandpass', f: 700, f2: 1500, dur: 0.4, vol: 0.03, a: 0.1, t: 0.1 })
    },
    // cutting a rope, prying open a cage, pushing a boulder
    ropeCut: G => {
      hiss(G, { type: 'highpass', f: 3600, dur: 0.05, vol: 0.09 }); hiss(G, { type: 'highpass', f: 4200, dur: 0.05, vol: 0.09, t: 0.08 })
      tone(G, { type: 'triangle', f: 420, f2: 170, dur: 0.12, vol: 0.12, t: 0.1 })
    },
    cagePry: G => {
      for (const [f, v] of [[523, 0.07], [1187, 0.05], [1873, 0.035]]) tone(G, { type: 'square', f, f2: f * 0.98, dur: 0.42, vol: v * 0.7, filter: { f: 3200 } })
      hiss(G, { type: 'bandpass', f: 2600, dur: 0.05, vol: 0.12, q: 2 })
    },
    stoneShift: G => {
      hiss(G, { type: 'lowpass', f: 700, f2: 320, dur: 0.32, vol: 0.2, buf: 'pink', a: 0.03 })
      tone(G, { type: 'sine', f: 120, f2: 62, dur: 0.16, vol: 0.18, t: 0.22 })
    },
    // A legend appears: a harp-like lydian glissando, high bells and swelling bass. About 3 s.
    legendIntro: G => {
      tone(G, { type: 'sine', f: mtof(36), dur: 2.8, vol: 0.12, a: 1.0 })
      hiss(G, { type: 'bandpass', f: 300, f2: 3000, dur: 2.4, vol: 0.04, q: 3, a: 1.4 })
      const lyd = [0, 2, 4, 6, 7, 9, 11]
      for (let i = 0; i < 14; i++) tone(G, { type: 'triangle', f: mtof(60 + lyd[i % 7] + 12 * Math.floor(i / 7)), dur: 0.9, vol: 0.05, t: 0.2 + i * 0.055 })
      for (const [m, t] of [[96, 1.1], [91, 1.45], [98, 1.8], [103, 2.2]]) {
        tone(G, { type: 'sine', f: mtof(m), dur: 1.2, vol: 0.04, t })
        tone(G, { type: 'sine', f: mtof(m) * 2.76, dur: 0.4, vol: 0.012, t })
      }
      arp(G, [60, 67, 74, 78], 0, { type: 'sine', dur: 1.8, vol: 0.035, t: 1.1, a: 0.4 })
    },
  }

  // ---------- Music ----------
  function startSong(sc, fadeIn) {
    const song = makeSong(sc)
    const t = ctx.currentTime
    song.out = ctx.createGain()
    song.filter = ctx.createBiquadFilter()
    song.filter.type = 'lowpass'
    song.filter.frequency.value = song.st.bright
    song.filter.Q.value = 0.5
    song.send = ctx.createGain()
    song.send.gain.value = song.st.send * song.st.gain
    song.filter.connect(song.out)
    song.out.connect(nodes.music)
    song.filter.connect(song.send).connect(nodes.reverb)
    // another song is still fading: start when it is almost inaudible
    let at = t + 0.08
    for (const s of songs) if (s.stopAt) at = Math.max(at, s.stopAt - (FADE_OUT - HANDOVER))
    song.out.gain.setValueAtTime(0.0001, t)
    song.out.gain.setValueAtTime(0.0001, at)
    song.out.gain.exponentialRampToValueAtTime(song.st.gain, at + (fadeIn ? FADE : 0.05))
    song.next = song.startAt = at
    const seen = places.get(sc.key)
    if (seen && now() - seen.t < RESUME_MS) song.bar = seen.bar
    songs.push(song)
    return song
  }

  // Stops a song. One that has not sounded yet is dropped; one playing fades out and starts no new
  // notes.
  function fadeOutSong(song, secs = FADE_OUT) {
    const t = ctx.currentTime
    if (song.stopAt && song.stopAt <= t + secs) return
    if (song.startAt > t) { disposeSong(song); return }
    if (!song.stopAt) places.set(song.sc.key, { bar: phraseStart(song.bar), t: now() })
    song.out.gain.cancelScheduledValues(t)
    song.out.gain.setValueAtTime(Math.max(0.0001, song.out.gain.value), t)
    song.out.gain.exponentialRampToValueAtTime(0.0001, t + secs)
    song.send.gain.setTargetAtTime(0, t, secs / 4)
    song.stopAt = t + secs
  }

  function disposeSong(song) {
    song.done = true
    const i = songs.indexOf(song)
    if (i >= 0) songs.splice(i, 1)
    // leave 2.5 s for tails (pads, reverb) before disconnecting
    const { out, filter, send } = song
    setTimeout(() => { for (const n of [out, filter, send]) { try { n.disconnect() } catch { /* ignore */ } } }, 2500)
  }


  // Instruments; all nodes connect to song.filter.
  function playInst(song, e, t, stepDur) {
    const dest = song.filter
    const dur = (e.len || 1) * stepDur
    const v = e.vel ?? 0.5
    const mk = (type, f) => osc(type, f, t)
    const gainEnv = (g, a, peak, rel) => env(g, t, a, peak, rel)
    const done = (srcs, all, end) => voice('music', srcs, all, end)
    switch (e.inst) {
      case 'pluck': {
        const o = mk('triangle', mtof(e.midi)), o2 = mk('sine', mtof(e.midi) * 2)
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'
        f.frequency.setValueAtTime(3200, t); f.frequency.exponentialRampToValueAtTime(700, t + 0.4)
        const g = ctx.createGain(), g2 = ctx.createGain(); g2.gain.value = 0.25
        const end = Math.min(1.4, dur + 0.5)
        gainEnv(g, 0.005, 0.12 * v, end)
        o.connect(f); o2.connect(g2).connect(f); f.connect(g).connect(dest)
        done([o, o2], [o, o2, f, g, g2], t + end + 0.05)
        break
      }
      case 'keys': {
        // Soft keys: a round sine, a quickly decaying second harmonic, no click at the attack
        const f0 = mtof(e.midi), o = mk('sine', f0), o2 = mk('sine', f0 * 2)
        const g = ctx.createGain(), g2 = ctx.createGain()
        const end = Math.min(2.6, dur + 0.7)
        gainEnv(g, 0.014, 0.15 * v, end); gainEnv(g2, 0.01, 0.035 * v, Math.min(0.6, end))
        o.connect(g).connect(dest); o2.connect(g2).connect(dest)
        done([o, o2], [o, o2, g, g2], t + end + 0.05)
        break
      }
      case 'nylon': {
        // Nylon string: a triangle through a quickly closing low-pass
        const f0 = mtof(e.midi), o = mk('triangle', f0)
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 0.4
        f.frequency.setValueAtTime(f0 * 5, t); f.frequency.exponentialRampToValueAtTime(f0 * 1.6, t + 0.25)
        const g = ctx.createGain()
        const end = Math.min(1.8, dur + 0.6)
        gainEnv(g, 0.009, 0.16 * v, end)
        o.connect(f).connect(g).connect(dest)
        done([o], [o, f, g], t + end + 0.05)
        break
      }
      case 'kalimba': {
        const f0 = mtof(e.midi), o = mk('sine', f0), o2 = mk('sine', f0 * 3)
        const g = ctx.createGain(), g2 = ctx.createGain()
        gainEnv(g, 0.008, 0.16 * v, 1.1); gainEnv(g2, 0.005, 0.018 * v, 0.14)
        o.connect(g).connect(dest); o2.connect(g2).connect(dest)
        done([o, o2], [o, o2, g, g2], t + 1.15)
        break
      }
      case 'strings':
      case 'horn': {
        // Strings / horn: slow attack, vibrato enters later
        const horn = e.inst === 'horn', f0 = mtof(e.midi), o = mk(horn ? 'sawtooth' : 'triangle', f0)
        const lfo = mk('sine', 4.8), lg = ctx.createGain()
        lg.gain.setValueAtTime(0, t); lg.gain.linearRampToValueAtTime(f0 * (horn ? 0.002 : 0.005), t + 0.6)
        lfo.connect(lg).connect(o.frequency)
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 0.4; f.frequency.value = horn ? Math.min(1800, f0 * 3.5) : f0 * 4
        const g = ctx.createGain(), a = Math.min(horn ? 0.05 : 0.14, dur * 0.4), end = dur + (horn ? 0.15 : 0.4), peak = (horn ? 0.09 : 0.08) * v
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(peak, t + a)
        g.gain.setValueAtTime(peak, t + Math.max(a, dur - 0.08))
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(f).connect(g).connect(dest)
        done([o, lfo], [o, lfo, lg, f, g], t + end + 0.05)
        break
      }
      case 'pizz': {
        // Short pluck
        const f0 = mtof(e.midi), o = mk('triangle', f0)
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 0.8
        f.frequency.setValueAtTime(f0 * 7, t); f.frequency.exponentialRampToValueAtTime(f0 * 1.5, t + 0.09)
        const g = ctx.createGain()
        gainEnv(g, 0.004, 0.22 * v, 0.2)
        o.connect(f).connect(g).connect(dest)
        done([o], [o, f, g], t + 0.25)
        break
      }
      case 'reed': {
        // Bass clarinet: a square through a low-pass, one short note
        const f0 = mtof(e.midi), o = mk('square', f0)
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 1.2; f.frequency.value = Math.min(1500, f0 * 4)
        const g = ctx.createGain(), end = Math.min(dur, 0.22) + 0.08
        gainEnv(g, 0.012, 0.1 * v, end)
        o.connect(f).connect(g).connect(dest)
        done([o], [o, f, g], t + end + 0.05)
        break
      }
      case 'detuned': {
        // Detuned music box: two reeds a quarter of a semitone apart beat against each other and
        // sag as if the spring were tired
        const f0 = mtof(e.midi) * 2, o = mk('sine', f0), o2 = mk('sine', f0 * 1.016), o3 = mk('sine', f0 * 2.76)
        const g = ctx.createGain(), g3 = ctx.createGain(), end = 2.8
        for (const x of [o, o2]) x.detune.linearRampToValueAtTime(-45, t + end)
        gainEnv(g, 0.002, 0.06 * v, end); gainEnv(g3, 0.002, 0.03 * v, 0.5)
        o.connect(g); o2.connect(g); g.connect(dest); o3.connect(g3).connect(dest)
        done([o, o2, o3], [o, o2, o3, g, g3], t + end + 0.05)
        break
      }
      case 'glassy': {
        // Glass: rises and vanishes slowly with a slight beating
        const end = dur + 1, g = ctx.createGain(), srcs = []
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.045 * v, t + dur * 0.45)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        for (const m of e.notes || [e.midi]) for (const d of [0, 14]) { const o = mk('sine', mtof(m)); o.detune.value = d; o.connect(g); srcs.push(o) }
        g.connect(dest)
        done(srcs, [...srcs, g], t + end + 0.05)
        break
      }
      case 'flute': {
        const o = mk('sine', mtof(e.midi))
        const lfo = mk('sine', 5.2), lg = ctx.createGain(); lg.gain.value = mtof(e.midi) * 0.006
        lfo.connect(lg).connect(o.frequency)
        const g = ctx.createGain()
        const end = dur + 0.25
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.075 * v, t + 0.07)
        g.gain.setValueAtTime(0.075 * v, t + Math.max(0.08, dur - 0.05))
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(g).connect(dest)
        done([o, lfo], [o, lfo, lg, g], t + end + 0.05)
        break
      }
      case 'marimba': {
        const f0 = mtof(e.midi)
        const o = mk('sine', f0), o2 = mk('sine', f0 * 4)
        const g = ctx.createGain(), g2 = ctx.createGain()
        gainEnv(g, 0.003, 0.14 * v, 0.7); gainEnv(g2, 0.002, 0.03 * v, 0.12)
        o.connect(g).connect(dest); o2.connect(g2).connect(dest)
        done([o, o2], [o, o2, g, g2], t + 0.75)
        break
      }
      case 'bell':
      case 'musicBox': {
        const f0 = mtof(e.midi) * (e.inst === 'musicBox' ? 2 : 1)
        const o = mk('sine', f0), o2 = mk('sine', f0 * 2.76)
        const g = ctx.createGain(), g2 = ctx.createGain()
        const end = e.inst === 'musicBox' ? 1.1 : 1.6
        gainEnv(g, 0.003, 0.09 * v, end); gainEnv(g2, 0.002, 0.025 * v, end * 0.3)
        o.connect(g).connect(dest); o2.connect(g2).connect(dest)
        done([o, o2], [o, o2, g, g2], t + end + 0.05)
        break
      }
      case 'square': {
        // Battle melody: a square through a low-pass, to soften it
        const o = mk('square', mtof(e.midi)), o2 = mk('square', mtof(e.midi))
        o2.detune.value = 8
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 1
        f.frequency.setValueAtTime(2600, t); f.frequency.exponentialRampToValueAtTime(1200, t + dur)
        const g = ctx.createGain()
        const end = dur + 0.08
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.05 * v, t + 0.01)
        g.gain.setTargetAtTime(0.032 * v, t + 0.02, 0.08)
        g.gain.setValueAtTime(0.032 * v, t + Math.max(0.03, dur - 0.02))
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(f); o2.connect(f); f.connect(g).connect(dest)
        done([o, o2], [o, o2, f, g], t + end + 0.05)
        break
      }
      case 'soft': {
        // Warm pad: one triangle per chord tone, panned alternately, rounded by a low-pass; half
        // the oscillators of the pad below
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = 900; f.Q.value = 0.2
        const g = ctx.createGain(), peak = 0.05 * v, end = dur + 0.9, srcs = []
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(peak, t + Math.min(0.9, dur * 0.4))
        g.gain.setValueAtTime(peak, t + dur * 0.8)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        e.notes.forEach((m, i) => { const o = mk('triangle', mtof(m)); o.detune.value = i % 2 ? 5 : -5; o.connect(f); srcs.push(o) })
        f.connect(g).connect(dest)
        done(srcs, [...srcs, f, g], t + end + 0.05)
        break
      }
      case 'warm':
      case 'airy':
      case 'glass':
      case 'dark': {
        // Pad: two slightly detuned oscillators per chord tone sharing one filter and envelope
        const type = e.inst === 'glass' ? 'triangle' : e.inst === 'airy' ? 'sine' : 'sawtooth'
        const cutoff = e.inst === 'dark' ? 700 : e.inst === 'warm' ? 1100 : 2400
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.frequency.value = Math.min(cutoff, song.st.bright); f.Q.value = 0.3
        const g = ctx.createGain()
        const peak = (type === 'sawtooth' ? 0.022 : 0.04) * v
        const end = dur + 0.9
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(peak, t + Math.min(0.8, dur * 0.4))
        g.gain.setValueAtTime(peak, t + dur * 0.85)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        const srcs = []
        for (const m of e.notes) for (const d of [-7, 7]) {
          const o = mk(type, mtof(m)); o.detune.value = d; o.connect(f); srcs.push(o)
        }
        f.connect(g).connect(dest)
        done(srcs, [...srcs, f, g], t + end + 0.05)
        break
      }
      case 'softBass': {
        const o = mk('triangle', mtof(e.midi))
        const g = ctx.createGain()
        const end = Math.min(dur, 2) + 0.15
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.16 * v, t + 0.02)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(g).connect(dest)
        done([o], [o, g], t + end + 0.05)
        break
      }
      case 'drone': {
        const o = mk('sine', mtof(e.midi)), o2 = mk('sine', mtof(e.midi + 7))
        const g = ctx.createGain()
        const end = dur
        g.gain.setValueAtTime(0.0001, t)
        g.gain.linearRampToValueAtTime(0.05 * v, t + 2)
        g.gain.setValueAtTime(0.05 * v, t + end - 2)
        g.gain.exponentialRampToValueAtTime(0.0001, t + end)
        o.connect(g); o2.connect(g); g.connect(dest)
        done([o, o2], [o, o2, g], t + end + 0.05)
        break
      }
      case 'pulseBass': {
        const o = mk('sawtooth', mtof(e.midi))
        const f = ctx.createBiquadFilter(); f.type = 'lowpass'; f.Q.value = 2
        f.frequency.setValueAtTime(900, t); f.frequency.exponentialRampToValueAtTime(220, t + dur)
        const g = ctx.createGain()
        gainEnv(g, 0.005, 0.12 * v, dur + 0.05)
        o.connect(f).connect(g).connect(dest)
        done([o], [o, f, g], t + dur + 0.1)
        break
      }
      default: playDrum(song, e, t)
    }
  }

  function playDrum(song, e, t) {
    const dest = song.filter
    const v = e.vel ?? 0.5
    const drumNoise = (type, f, q, d, peak, buf) => {
      const s = noiseSrc(buf || 'white', t)
      const fl = ctx.createBiquadFilter(); fl.type = type; fl.frequency.value = f; fl.Q.value = q
      const g = ctx.createGain(); env(g, t, 0.002, peak, d)
      s.connect(fl).connect(g).connect(dest)
      voice('music', [s], [s, fl, g], t + d + 0.03)
    }
    const drumTone = (type, f, f2, d, peak) => {
      const o = osc(type, f, t)
      o.frequency.exponentialRampToValueAtTime(f2, t + d)
      const g = ctx.createGain(); env(g, t, 0.002, peak, d)
      o.connect(g).connect(dest)
      voice('music', [o], [o, g], t + d + 0.03)
    }
    switch (e.inst) {
      case 'kick': drumTone('sine', 120, 42, 0.22, 0.3 * v); break
      case 'snare': drumNoise('bandpass', 1900, 0.8, 0.14, 0.16 * v); drumTone('triangle', 200, 150, 0.08, 0.08 * v); break
      case 'hat': drumNoise('highpass', 7500, 0.7, 0.04, 0.06 * v); break
      case 'shaker': drumNoise('bandpass', 6000, 1.2, 0.06, 0.07 * v); break
      case 'rim': drumTone('triangle', 900, 700, 0.04, 0.08 * v); break
      case 'wood': drumTone('sine', 780 + Math.random() * 120, 600, 0.06, 0.12 * v); break
      case 'brush': drumNoise('bandpass', 3500, 0.6, 0.18, 0.06 * v, 'pink'); break
      case 'handDrum': drumTone('sine', 210, 120, 0.2, 0.22 * v); drumNoise('lowpass', 700, 0.7, 0.05, 0.05 * v, 'pink'); break
      case 'thump': drumTone('sine', 150, 90, 0.12, 0.2 * v); break
      case 'tom': drumTone('sine', 160, 80, 0.2, 0.25 * v); break
      case 'drip': drumTone('sine', 1000 + Math.random() * 800, 2400, 0.08, 0.08 * v); break
      default: break
    }
  }

  // ---------- Ambient beds ----------
  // Buffers (birds, crickets, drips, raindrops) are rendered on first use and kept.
  function bedBuffer(name) {
    if (bedBufs[name]) return bedBufs[name]
    const sr = ctx.sampleRate
    const buf = ctx.createBuffer(1, Math.floor(sr * BED_SECONDS[name]), sr)
    const d = buf.getChannelData(0)
    BED_RENDER[name](d, sr, mulberry32(hash('bed', name)))
    // fade 20 ms at both ends, so the loop does not click
    const edge = Math.floor(sr * 0.02)
    for (let i = 0; i < edge; i++) { const k = i / edge; d[i] *= k; d[d.length - 1 - i] *= k }
    return (bedBufs[name] = buf)
  }
  // Beds stay well below the music: players have no separate control for ambience.
  const BED_LEVEL = { waves: 0.045, wind: 0.06, birds: 0.035, crickets: 0.025, drips: 0.05, fire: 0.07, breeze: 0.018, chatter: 0.04, kitchen: 0.03 }
  // Builds a bed from looped sources, fixed filters and slow oscillators; nodes are created only
  // when it appears.
  function makeBed(name, t) {
    const g = ctx.createGain()
    const level = BED_LEVEL[name]
    const srcs = [], all = [g]
    const loop = buf => { const s = ctx.createBufferSource(); s.buffer = buf; s.loop = true; srcs.push(s); all.push(s); return s }
    const lfo = (rate, depth, param) => { const o = osc('sine', rate, t); const d = ctx.createGain(); d.gain.value = depth; o.connect(d).connect(param); srcs.push(o); all.push(o, d) }
    const filt = (type, f, q) => { const x = ctx.createBiquadFilter(); x.type = type; x.frequency.value = f; x.Q.value = q; all.push(x); return x }
    const body = ctx.createGain(); body.gain.value = 1; all.push(body)
    if (name === 'waves') {
      // Waves: pink noise through a low-pass whose volume and cutoff swell slowly
      const f = filt('lowpass', 650, 0.4)
      loop(noise.pink).connect(f).connect(body)
      body.gain.value = 0.7; lfo(0.085, 0.3, body.gain); lfo(0.06, 260, f.frequency)
    } else if (name === 'wind' || name === 'breeze') {
      const f = filt('bandpass', 520, 0.7)
      loop(noise.white).connect(f).connect(body)
      body.gain.value = 0.45; lfo(0.07, 0.25, body.gain); lfo(0.045, 240, f.frequency)
    } else {
      const f = filt('highpass', { fire: 90, drips: 600, chatter: 120, kitchen: 700 }[name] || 1500, 0.5)
      loop(bedBuffer(name)).connect(f).connect(body)
      // a second, slightly slower copy with another start hides the loop
      if (name !== 'drips') { const s2 = loop(bedBuffer(name)); s2.playbackRate.value = 0.93; const g2 = ctx.createGain(); g2.gain.value = 0.6; all.push(g2); s2.connect(g2).connect(f) }
    }
    body.connect(g).connect(nodes.amb)
    g.gain.setValueAtTime(0, t)
    g.gain.linearRampToValueAtTime(level, t + FADE)
    srcs.forEach((s, i) => { if (s.loop) s.start(t, (i * 1.7) % 2) })
    live.ambient++
    return { name, g, srcs, all }
  }
  function dropBed(bed) {
    const t = ctx.currentTime
    bed.g.gain.cancelScheduledValues(t)
    bed.g.gain.setValueAtTime(bed.g.gain.value, t)
    bed.g.gain.linearRampToValueAtTime(0, t + FADE)
    for (const s of bed.srcs) { try { s.stop(t + FADE + 0.05) } catch { /* ignore */ } }
    let gone = false
    bed.srcs[0].onended = () => {
      if (gone) return
      gone = true
      live.ambient--
      for (const n of bed.all) { try { n.disconnect() } catch { /* ignore */ } }
    }
  }
  // names: the wanted beds. Those playing stay, others fade out, missing ones fade in.
  function setBeds(names) {
    if (!ctx || role === 'secondary') return
    for (const [name, bed] of beds) if (!names.includes(name)) { beds.delete(name); dropBed(bed) }
    for (const name of names) if (!beds.has(name) && BED_LEVEL[name]) beds.set(name, makeBed(name, ctx.currentTime))
  }

  // ---------- Rain ----------
  function setRain(level, indoor) {
    if (!ctx || role === 'secondary') return
    const t = ctx.currentTime
    if (rain && (rain.level !== level || rain.indoor !== indoor)) {
      const r = rain; rain = null
      r.g.gain.cancelScheduledValues(t)
      r.g.gain.setValueAtTime(r.g.gain.value, t)
      r.g.gain.linearRampToValueAtTime(0, t + FADE)
      for (const s of r.srcs) { try { s.stop(t + FADE + 0.05) } catch { /* ignore */ } }
    }
    if (!level || rain) return
    const src = ctx.createBufferSource()
    src.buffer = noise.pink; src.loop = true
    const hp = ctx.createBiquadFilter(); hp.type = 'highpass'; hp.frequency.value = indoor ? 200 : 500
    const lp = ctx.createBiquadFilter(); lp.type = 'lowpass'; lp.frequency.value = indoor ? 900 : level === 2 ? 5000 : 3600
    const g = ctx.createGain()
    // rain follows the effect volume (ambient bus) and stays below the region's music
    const target = (level === 2 ? 0.1 : 0.06) * (indoor ? 0.6 : 1)
    g.gain.setValueAtTime(0, t)
    g.gain.linearRampToValueAtTime(target, t + FADE)
    src.connect(hp).connect(lp).connect(g).connect(nodes.amb)
    // raindrops: a looped pre-rendered buffer, a little faster in thunderstorms
    const drops = ctx.createBufferSource()
    drops.buffer = bedBuffer('drops'); drops.loop = true
    drops.playbackRate.value = level === 2 ? 1.25 : 1
    const dg = ctx.createGain(); dg.gain.value = indoor ? 0.25 : 0.6
    drops.connect(dg).connect(g)
    src.start(t); drops.start(t)
    rain = { srcs: [src, drops], g, level, indoor, heard: wallClock() }
    live.ambient++
    src.onended = () => { live.ambient--; for (const n of [src, drops, dg, hp, lp, g]) { try { n.disconnect() } catch { /* ignore */ } } }
  }

  // Thunder: time and distance come from the same timetable as the lightning on screen (strikes in
  // weather.js), so light comes first and sound later.
  function rainTick(t) {
    if (!rain || rain.level !== 2) return
    const wall = wallClock(), to = wall + LOOKAHEAD
    // What was missed in the background is skipped.
    for (const s of rumbles(Math.max(rain.heard, wall - 0.3), to, stormNear)) thunder(t + Math.max(0, s.heard - wall), s.dist, rain.indoor)
    rain.heard = Math.max(rain.heard, to)
  }
  // Thunder: a low roll plus a low-mid layer for laptop speakers, which cannot play the lowest
  // part; near bolts start with a crack. Every roll differs.
  function thunder(at, dist, indoor) {
    const dur = 2.8 + dist * 2.4, n = 64, roll = new Float32Array(n)
    let swell = 1
    for (let i = 0; i < n; i++) {
      const k = i / (n - 1), rise = Math.min(1, k * dur / (0.05 + dist * 0.5))
      if (i % 5 === 0) swell = 0.35 + Math.random() * 0.65
      roll[i] = i === n - 1 ? 0 : rise * Math.exp(-k * 3.4) * ((roll[i - 1] || 0) > 0 ? 0.6 + 0.4 * swell : 1) * (i ? 1 : 0)
    }
    const out = ctx.createGain(); out.gain.value = (1.05 - dist * 0.4) * (indoor ? 0.5 : 1)
    const srcs = [], all = [out]
    const layer = (buf, type, from, to, q, level, curve, len) => {
      const s = noiseSrc(buf, at), f = ctx.createBiquadFilter(), g = ctx.createGain()
      f.type = type; f.Q.value = q
      f.frequency.setValueAtTime(from, at); f.frequency.exponentialRampToValueAtTime(to, at + len)
      g.gain.setValueAtTime(0, at)
      g.gain.setValueCurveAtTime(curve.map(v => v * level), at, len)
      s.connect(f).connect(g).connect(out)
      srcs.push(s); all.push(s, f, g)
    }
    layer('pink', 'lowpass', 520 - dist * 300, 90, 0.5, 0.55, roll, dur)
    layer('pink', 'bandpass', indoor ? 260 : 440 - dist * 90, 210, 0.7, indoor ? 0.4 : 0.8, roll, dur)
    if (dist < 0.4 && !indoor) layer('white', 'bandpass', 2400, 700, 0.6, 0.16, Float32Array.from({ length: 16 }, (_, i) => i ? Math.exp(-i / 3) * (i === 15 ? 0 : 1) : 0), 0.35)
    out.connect(nodes.amb)
    voice('ambient', srcs, all, at + dur + 0.1)
  }

  // ---------- Look-ahead scheduler ----------
  // Every 25 ms, without allocating arrays (iterates backwards, so songs can be removed on the
  // way).
  function schedule(t, horizon) {
    for (let k = songs.length - 1; k >= 0; k--) {
      const song = songs[k]
      if (song.stopAt && t > song.stopAt) { disposeSong(song); continue }
      // back from throttling or suspension: skip the backlog instead of scheduling it all at once
      if (song.next < t - 0.1) song.next = t + 0.02
      const stepDur = 60 / song.st.bpm / 4
      while (song.next < horizon) {
        const s = song.step % 16
        if (s === 0) song.events = barEvents(song, song.bar)
        // swing: composed tunes swing the second eighth, generated ones the sixteenths
        const swing = song.bars ? (s % 4 === 2 ? song.st.swing * 2 * stepDur : 0) : s % 2 === 1 ? song.st.swing * stepDur : 0
        if (!song.stopAt) { // a fading song only lets its notes ring out
          const evs = song.events[s]
          for (let i = 0; i < evs.length; i++) playInst(song, evs[i], song.next + swing, stepDur)
        }
        song.next += stepDur
        song.step++
        if (song.step % 16 === 0) song.bar++
      }
    }
    rainTick(t)
  }
  function tick() {
    if (!ctx || ctx.state !== 'running' || !enabled) return
    // The hysteresis of story moods follows the clock, so the region's music returns in time even
    // without packets (the server sends fewer while nobody moves).
    if (wantScene && role !== 'secondary') {
      const m = director.update(now(), wantScene.story, false)
      if (m !== appliedMood) applyScene(true)
    }
    const t = ctx.currentTime
    schedule(t, t + LOOKAHEAD)
  }

  function startTimer() {
    if (!timer && !destroyed && !opts.context) timer = setInterval(tick, TICK_MS)
  }
  function stopTimer() {
    if (timer) { clearInterval(timer); timer = null }
  }

  // Applies the wanted scene (after unlocking or enabling).
  function applyScene(fadeIn) {
    if (!ctx || !enabled || role === 'secondary' || !wantScene) return
    const sc = normalize(wantScene, director.active)
    appliedMood = director.active
    if (sc.key !== sceneKey || !songs.some(s => !s.stopAt)) {
      for (const s of songs.slice()) fadeOutSong(s)
      startSong(sc, fadeIn)
      sceneKey = sc.key
    }
    for (const s of songs) if (!s.stopAt) s.sc.voice = sc.voice
    rainWant = sc.rainLevel; rainIndoor = sc.indoor; stormNear = sc.near
    setRain(rainWant, rainIndoor)
    setBeds(sc.beds)
  }

  // ---------- Visibility: suspend in the background ----------
  function onVisibility() {
    if (!ctx) return
    if (doc.hidden) { hiddenSuspended = true; ctx.suspend().catch(() => {}) }
    else if (hiddenSuspended) { hiddenSuspended = false; if (enabled) ctx.resume().catch(() => {}) }
  }
  if (doc) doc.addEventListener('visibilitychange', onVisibility)

  // ---------- Public API ----------
  const api = {
    role,
    // Call on the first user gesture: creates or resumes the AudioContext.
    unlock() {
      if (destroyed) return Promise.resolve(false)
      try {
        if (!ctx && !build()) return Promise.resolve(false)
      } catch { return Promise.resolve(false) }
      startTimer()
      listenGestures()
      // iOS / old WebKit: only playing a silent 1-sample buffer inside the gesture really unlocks
      try {
        const b = ctx.createBufferSource()
        b.buffer = ctx.createBuffer(1, 1, ctx.sampleRate)
        b.connect(ctx.destination); b.start(0)
        b.onended = () => { try { b.disconnect() } catch { /* ignore */ } }
      } catch { /* ignore */ }
      const p = enabled ? resumeCtx() : Promise.resolve()
      return p.then(() => { applyScene(true); return true }, () => false)
    },

    setEnabled(on) {
      enabled = !!on
      save(prefix, 'enabled', enabled)
      if (!ctx) return
      applyVolumes(true) // mute takes effect at once
      if (enabled) {
        resumeCtx().catch?.(() => {})
        applyScene(true)
      } else {
        // Stops music, rain and beds to free the CPU; enabling again fades in from the start.
        for (const s of songs.slice()) { fadeOutSong(s); if (!s.done) disposeSong(s) }
        sceneKey = ''
        setRain(0, false)
        setBeds([])
        for (const g of groups.slice()) g.kill()
      }
    },
    isEnabled: () => enabled,

    setVolumes(v = {}) {
      for (const k of ['master', 'music', 'sfx']) {
        if (typeof v[k] === 'number' && Number.isFinite(v[k])) { vol[k] = clamp(v[k], 0, 1); save(prefix, k, vol[k]) }
      }
      // Not stored: the couch host multiplies the effect volume into each sound per seat, so
      // ambience must follow 1P's setting separately.
      if (typeof v.ambient === 'number' && Number.isFinite(v.ambient)) ambient = clamp(v.ambient, 0, 1)
      applyVolumes(false)
    },
    getVolumes: () => ({ ...vol }),

    // Plays a named effect. opts: { volume 0-1, pitch semitones, pan -1..1, delay s, surface,
    // strength, index, channel }. channel keeps separate rate limits: the couch host uses one per
    // seat, so both players' steps are heard.
    play(cue, o = {}) {
      if (!enabled || !ctx || ctx.state === 'closed' || destroyed) return false
      const recipe = RECIPES[cue]
      if (!recipe) return false
      // Limit by the moment it sounds: three wobbles scheduled together with different delays must
      // all play.
      const tNow = now() + Math.max(0, o.delay || 0) * 1000
      const gap = RATE[cue] ?? 30
      const key = (o.channel || '') + cue
      if (lastPlayed[key] != null && Math.abs(tNow - lastPlayed[key]) < gap) { limited++; return false }
      lastPlayed[key] = tNow
      if ((ctx.state === 'suspended' || ctx.state === 'interrupted') && !hiddenSuspended) resumeCtx().catch?.(() => {})
      try {
        const { g, t0 } = newGroup(cue, PRIORITY[cue] ?? 2, clamp(o.volume ?? 1, 0, 2), o.pan)
        const G = { g, t0, delay: Math.max(0, o.delay || 0), pitch: Math.pow(2, (o.pitch || 0) / 12), opts: o }
        recipe(G)
        if (!g.voices.size) g.close()
        totalPlayed++
        const d = AUTO_DUCK[cue]
        if (d && o.duck !== false) api.duck(d[0], d[1])
        return true
      } catch (err) {
        if (opts.debug) console.warn('[audio] cue failed', cue, err)
        return false
      }
    },

    // Changes the music scene; does nothing if it is the same. scene.story is the wanted mood (one
    // of MOODS), which takes effect after hysteresis, or at once with a new region or mode.
    music(scene, immediate = false) {
      wantScene = scene ? { ...scene } : null
      if (scene) {
        const base = normalize(scene, null).key
        director.update(now(), scene.story, base !== baseKey)
        baseKey = base
      } else { baseKey = ''; director.reset() }
      if (role === 'secondary' || !ctx || !enabled) return
      if (!scene) {
        for (const song of songs.slice()) {
          if (immediate) {
            places.set(song.sc.key, { bar: phraseStart(song.bar), t: now() })
            song.out.gain.cancelScheduledValues(ctx.currentTime)
            song.out.gain.value = 0
            song.send.gain.value = 0
            disposeSong(song)
          } else fadeOutSong(song, FADE_STOP)
        }
        sceneKey = ''
        setRain(0, false)
        setBeds([])
        return
      }
      applyScene(true)
    },
    // the mood in effect, after hysteresis
    mood: () => director.active,

    // Offline render tests: schedules the next seconds of music at once (time stands still in an
    // OfflineAudioContext before rendering). _thunder strikes immediately.
    _thunder(dist, indoor) { if (ctx) thunder(ctx.currentTime + 0.05, dist, !!indoor) },
    _pump(seconds) {
      if (!ctx) return
      if (wantScene) { director.update(now(), wantScene.story, true); applyScene(false) }
      for (const song of songs) song.next = Math.min(song.next, 0.02)
      schedule(0, seconds)
    },

    // Lowers the music by amount (0-1) for seconds, then restores it smoothly.
    duck(amount = 0.5, seconds = 1) {
      if (!nodes) return
      const t = ctx.currentTime
      const p = nodes.duck.gain
      const target = clamp(1 - amount, 0, 1)
      const until = t + Math.max(0.05, seconds)
      if (api._duckUntil > t && api._duckTarget <= target && api._duckUntil >= until) return
      const lvl = Math.min(target, api._duckUntil > t ? api._duckTarget : 1)
      const end = Math.max(until, api._duckUntil > t ? api._duckUntil : 0)
      p.cancelScheduledValues(t)
      p.setValueAtTime(p.value, t)
      p.setTargetAtTime(lvl, t, 0.04)
      p.setTargetAtTime(1, end, 0.35)
      api._duckUntil = end; api._duckTarget = lvl
    },
    _duckUntil: 0,
    _duckTarget: 1,

    suspend() { if (ctx) return ctx.suspend().catch(() => {}); return Promise.resolve() },
    resume() { if (ctx && enabled) return ctx.resume().catch(() => {}); return Promise.resolve() },

    stats() {
      let level
      if (nodes?.meter) {
        const buf = new Float32Array(nodes.meter.fftSize)
        nodes.meter.getFloatTimeDomainData(buf)
        let pk = 0, sum = 0
        for (const x of buf) { pk = Math.max(pk, Math.abs(x)); sum += x * x }
        level = { peak: pk, rms: Math.sqrt(sum / buf.length) }
      }
      return {
        state: ctx ? ctx.state : 'none',
        enabled, role,
        musicVoices: live.music,
        sfxVoices: live.sfx,
        ambientVoices: live.ambient,
        sfxGroups: groups.length,
        songs: songs.length,
        scene: sceneKey,
        mood: director.active,
        beds: [...beds.keys()],
        rain: rain ? rain.level : 0,
        played: totalPlayed, stolen, rateLimited: limited,
        bpm: songs.find(s => !s.stopAt)?.st.bpm || 0,
        musicGain: nodes?.music.gain.value,
        duckGain: nodes?.duck.gain.value,
        level,
      }
    },

    destroy() {
      if (destroyed) return
      destroyed = true
      stopTimer()
      if (doc) doc.removeEventListener('visibilitychange', onVisibility)
      if (doc && gestures) for (const type of ['touchend', 'pointerup', 'click', 'keydown']) doc.removeEventListener(type, onGesture, { capture: true })
      songs.length = 0
      beds.clear()
      groups.length = 0
      rain = null
      // an injected context (offline rendering) belongs to the caller and is not closed
      if (ctx && !opts.context) { try { ctx.close()?.catch?.(() => {}) } catch { /* ignore */ } }
      ctx = null; nodes = null
    },
  }
  return api
}

// Music player. music is what should play now: { scene, rest } for synthesised music (rest lowers
// it), { track, volume, cut } for an mp3 (cut stops the synthesised music at once), or neither to
// stop (reset loads the mp3 from the start next time). The rules are in music() in game.js. In
// couch host mode 1P's page computes it and the host (couch.js) plays it; otherwise this page does.
export function musicPlayer(audio, song = new Audio()) {
  let track = ''
  return m => {
    if (!m.scene && !m.track) {
      song.pause()
      if (m.reset) track = ''
      audio.music(null)
      return
    }
    if (m.scene) {
      song.pause()
      track = ''
      audio.music(m.scene)
      if (m.rest) audio.duck(0.8, 1)
      return
    }
    audio.music(null, !!m.cut)
    if (m.track !== track) {
      song.src = './' + m.track + '.mp3'
      song.loop = true
      track = m.track
    }
    song.volume = m.volume
    if (song.paused) song.play().catch(() => {})
  }
}
