// The instruments that play the music's notes.
import { mtof } from './numbers.js'

// Instruments and drums of the music; all nodes connect to song.filter. synth is the synthesiser in
// createAudio, whose ctx exists only after unlocking.
export function createInstruments(synth) {
  const { osc, noiseSrc, env, voice } = synth
  function playInst(song, e, t, stepDur) {
    const { ctx } = synth, dest = song.filter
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
    const { ctx } = synth, dest = song.filter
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
  return { playInst }
}
