// From a scene of the game (region, night, rain, mood) to the tune, style, ambient beds and key
// that play there. The table of story moments is in story_music.js.
import { variantFor } from '../story_music.js'
import { STYLES } from './tunes.js'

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
