// The game's synthesiser: everything is made with the Web Audio API and no files are loaded,
// except by musicPlayer. createAudio owns the AudioContext, volumes, voices, effect groups and the
// scheduler; what is played is in audio/.
// Signal path: voices, music or effects bus, master volume, compressor, limiter, output, so it
// never clips. Every voice disconnects its nodes when it ends and is counted; stats() shows active
// voices, to catch leaks.
// Music is generated bar by bar and loops after 64 bars; a look-ahead scheduler (every 25 ms, 0.15
// s ahead) places the notes.
// In couch play with two iframes, secondary plays effects only, or the music would be heard twice.
import { mulberry32, clamp } from './audio/numbers.js'
import { MAX_SFX, RATE, AUTO_DUCK, PRIORITY } from './audio/cues.js'
import { normalize } from './audio/scenes.js'
import { makeSong, barEvents, phraseStart } from './audio/composer.js'
import { createStoryDirector } from './audio/story_director.js'
import { createRecipes } from './audio/recipes.js'
import { createInstruments } from './audio/instruments.js'
import { LOOKAHEAD, FADE, createAmbience } from './audio/ambience.js'
export { CUES, NEW_CUES, _tables } from './audio/cues.js'
export { _tunes } from './audio/tunes.js'
export {
  REGION_FAMILY, REGION_TUNE, FAMILIES, VARIANTS, CH5_LAB, chapterMusic, MODES, MOODS, BEDS,
  VOICES, ambientFor, normalize
} from './audio/scenes.js'
export { makeSong, barEvents } from './audio/composer.js'
export { createStoryDirector } from './audio/story_director.js'
export { BED_RENDER, BED_SECONDS } from './audio/ambience.js'
export { musicPlayer } from './audio/music_player.js'

const PREFIX_DEFAULT = 'summer.audio.'
const TICK_MS = 25 // scheduler interval
const FADE_OUT = 1.2 // fade-out of the old tune
const HANDOVER = 0.7 // the new tune waits until the old one has faded this long (about -45 dB), so two melodies never overlap
const FADE_STOP = 0.35 // fade when synthesised music stops for a battle or an mp3
const RESUME_MS = 180000 // returning to the same tune within three minutes resumes at its phrase (rooms, battles)

// Storage (every access in try/catch).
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

  // What the parts below use; ctx, nodes and noise are read when needed, since they exist only after
  // unlocking.
  const synth = {
    get ctx() { return ctx }, get nodes() { return nodes }, get noise() { return noise },
    osc, noiseSrc, env, voice, live, role,
  }
  const RECIPES = createRecipes({ tone, hiss })
  const { playInst } = createInstruments(synth)
  const ambience = createAmbience(synth)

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
    ambience.rainTick(t, stormNear)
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
    ambience.setRain(rainWant, rainIndoor)
    ambience.setBeds(sc.beds)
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
        ambience.setRain(0, false)
        ambience.setBeds([])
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
        ambience.setRain(0, false)
        ambience.setBeds([])
        return
      }
      applyScene(true)
    },
    // the mood in effect, after hysteresis
    mood: () => director.active,

    // Offline render tests: schedules the next seconds of music at once (time stands still in an
    // OfflineAudioContext before rendering). _thunder strikes immediately.
    _thunder(dist, indoor) { if (ctx) ambience.thunder(ctx.currentTime + 0.05, dist, !!indoor) },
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
        beds: ambience.bedNames(),
        rain: ambience.rainLevel(),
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
      ambience.clear()
      groups.length = 0
      // an injected context (offline rendering) belongs to the caller and is not closed
      if (ctx && !opts.context) { try { ctx.close()?.catch?.(() => {}) } catch { /* ignore */ } }
      ctx = null; nodes = null
    },
  }
  return api
}
