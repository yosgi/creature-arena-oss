// How each named effect sounds.
import { mtof, clamp } from './numbers.js'

// All effects by cue name, built from two voices of the synthesiser: tone (a gliding note) and hiss
// (filtered noise).
export function createRecipes({ tone, hiss }) {
  const arp = (G, notes, step, o) => notes.forEach((m, i) => tone(G, { ...o, f: mtof(m), t: (o.t || 0) + i * step }))

  // Recipes of all effects. G has t0, pitch (factor), delay and opts.
  return {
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
    // Timed press (game/timing.js): two faint ticks lead to the moment, and a plain tap answers the
    // press at once. The referee's answer follows: a clear note, a fifth and a sparkle when it was
    // perfect, and nothing when it was off. Two partners in time together: a small chord.
    timingLead: G => tone(G, { type: 'sine', f: 620, dur: 0.05, vol: 0.035 }),
    timingPress: G => hiss(G, { type: 'bandpass', f: 1500, dur: 0.035, vol: 0.11, q: 1.6 }),
    timingBoth: G => arp(G, [72, 79, 84], 0.05, { type: 'sine', dur: 0.4, vol: 0.06 }),
    timingGood: G => {
      hiss(G, { type: 'bandpass', f: 2400, dur: 0.04, vol: 0.14, q: 1.4 })
      tone(G, { type: 'triangle', f: mtof(79), dur: 0.2, vol: 0.16 })
    },
    timingPerfect: G => {
      hiss(G, { type: 'bandpass', f: 3200, dur: 0.05, vol: 0.16, q: 1.4 })
      arp(G, [79, 86], 0.055, { type: 'triangle', dur: 0.32, vol: 0.17 })
      tone(G, { type: 'sine', f: mtof(98), dur: 0.35, vol: 0.05, t: 0.11 })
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
    // High five: a bright smack and a small happy third
    clap: G => {
      hiss(G, { type: 'bandpass', f: 1900, f2: 1100, dur: 0.07, vol: 0.2, q: 0.8 })
      hiss(G, { type: 'highpass', f: 3200, dur: 0.03, vol: 0.08, t: 0.004 })
      tone(G, { type: 'triangle', f: mtof(79), dur: 0.1, vol: 0.07, t: 0.07 })
      tone(G, { type: 'triangle', f: mtof(83), dur: 0.24, vol: 0.07, t: 0.14 })
    },
    // Camera: the mirror goes up, the shutter falls
    shutter: G => {
      hiss(G, { type: 'bandpass', f: 3400, f2: 2200, dur: 0.035, vol: 0.14, q: 1.4 })
      tone(G, { type: 'triangle', f: 420, f2: 260, dur: 0.04, vol: 0.08 })
      hiss(G, { type: 'bandpass', f: 2300, f2: 1300, dur: 0.05, vol: 0.12, q: 1.4, t: 0.085 })
      tone(G, { type: 'sine', f: 200, f2: 130, dur: 0.05, vol: 0.08, t: 0.09 })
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
}
