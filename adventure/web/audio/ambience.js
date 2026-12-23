// Ambient beds (waves, wind, birds, crickets, drips, rain) and thunder. They have their own bus
// that follows effect volume and mute, use looped noise or pre-rendered buffers, and create no
// nodes in the scheduler.
import { rumbles, wallClock } from '../weather.js'
import { mulberry32, hash } from './numbers.js'

export const LOOKAHEAD = 0.15 // scheduling horizon (s)
export const FADE = 1.5 // fade of ambient beds and rain, and fade-in of a new tune

// Pre-rendered buffers of ambient beds (computed once, looped).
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

// Ambience: looped beds (waves, wind, birds, crickets) and rain with thunder, on their own bus.
// synth is the synthesiser in createAudio, whose ctx exists only after unlocking.
export function createAmbience(synth) {
  const { osc, noiseSrc, voice, live, role } = synth
  const beds = new Map() // beds playing now: name to { g, srcs, all }
  const bedBufs = Object.create(null) // pre-rendered bed buffers, created on demand
  let rain = null // rain layer

  // Buffers (birds, crickets, drips, raindrops) are rendered on first use and kept.
  function bedBuffer(name) {
    if (bedBufs[name]) return bedBufs[name]
    const { ctx } = synth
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
    const { ctx, nodes, noise } = synth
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
    const { ctx } = synth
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
    const { ctx } = synth
    if (!ctx || role === 'secondary') return
    for (const [name, bed] of beds) if (!names.includes(name)) { beds.delete(name); dropBed(bed) }
    for (const name of names) if (!beds.has(name) && BED_LEVEL[name]) beds.set(name, makeBed(name, ctx.currentTime))
  }

  function setRain(level, indoor) {
    const { ctx, nodes, noise } = synth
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
  // near: Raikou is in this region, so thunder is nearer.
  function rainTick(t, near) {
    if (!rain || rain.level !== 2) return
    const wall = wallClock(), to = wall + LOOKAHEAD
    // What was missed in the background is skipped.
    for (const s of rumbles(Math.max(rain.heard, wall - 0.3), to, near)) thunder(t + Math.max(0, s.heard - wall), s.dist, rain.indoor)
    rain.heard = Math.max(rain.heard, to)
  }
  // Thunder: a low roll plus a low-mid layer for laptop speakers, which cannot play the lowest
  // part; near bolts start with a crack. Every roll differs.
  function thunder(at, dist, indoor) {
    const { ctx, nodes } = synth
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

  // Forgets everything without fading, when the AudioContext is closed.
  function clear() {
    beds.clear()
    rain = null
  }
  return { setBeds, setRain, rainTick, thunder, clear, bedNames: () => [...beds.keys()], rainLevel: () => (rain ? rain.level : 0) }
}
