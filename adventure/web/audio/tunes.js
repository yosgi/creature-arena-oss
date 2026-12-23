// Styles and composed tunes, and reading their notation.

// ---------- Styles ----------
// root: MIDI key note; scale: scale of the melody; prog: sets of 4-bar chord progressions
// ([semitones from root, quality]); tune: a composed tune (key of TUNES), without which scale /
// prog generate one; lead2: lead instrument of the second round; pat: sixteen steps of the
// arpeggio; lead / arp / bass / pad: instruments, '' for none; perc: percussion style; send:
// reverb; bright: cutoff of the main filter. EERIE is shared by the uncanny mood and the lab's
// tune.
const EERIE = { bpm: 52, root: 57, lead: 'detuned', lead2: 'glassy', arp: '', bass: '', pad: 'glassy', perc: 'none', send: 0.75, bright: 5200, swing: 0, pat: '', eerie: true }
export const STYLES = {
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

// Composed tunes.
// Original melodies written for this game. Four phrases each: A (stops halfway), A with ending E
// (comes home), B, A with E.
// - Melody: 8 cells per bar (eighths); 1-7 are degrees of the major scale, b / # alter, ' octave
//   up, "," octave down, - hold, . rest; bars are separated by a bar line.
// - Chords: one per bar, degree and quality (M is omitted); keys with e are the chords of the E
//   bars.
// - st: parameters laid over the style.
export const TUNES = {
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
export function tuneBars(name) {
  if (PARSED[name]) return PARSED[name]
  const t = TUNES[name]
  const part = (bars, chords) => bars.split('|').map((b, i) => ({ notes: parseBar(b), chord: parseChord(chords.split(' ')[i]) }))
  const a = part(t.a, t.ac), home = [...a.slice(0, 3), ...part(t.e, t.ec)], b = part(t.b, t.bc)
  return (PARSED[name] = [...a, ...home, ...b, ...home])
}
export const _tunes = { TUNES, tuneBars }
