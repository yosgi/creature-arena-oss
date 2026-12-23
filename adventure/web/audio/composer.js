// Writes the music: turns a scene's style and tune into the notes of each bar.
import { mulberry32, hash, clamp, pick } from './numbers.js'
import { STYLES, TUNES, tuneBars } from './tunes.js'
import { VARIANTS, VOICES } from './scenes.js'

const CYCLE_BARS = 64 // length of the music loop (bars)
const CHORD = { M: [0, 4, 7], m: [0, 3, 7], M7: [0, 4, 7, 11], m7: [0, 3, 7, 10], sus: [0, 5, 7], add9: [0, 4, 7, 14], 6: [0, 4, 7, 9], tri: [0, 6], cold: [0, 13] }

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
export const phraseStart = bar => (bar % CYCLE_BARS < 2 ? 0 : bar - ((bar % CYCLE_BARS) - 2) % 4)
function sc_isIntro(cyc) { return cyc < 2 } // two bars without melody start every loop, as an intro
