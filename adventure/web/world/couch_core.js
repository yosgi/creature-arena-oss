// When the host draws the field of couch play (core.js) and when the two seats draw their own. It has no
// fault that stays: while the host cannot draw, each seat shows its own half with everything in it, and the
// host takes over again as soon as it can.
const FIRST = 2000, LONGEST = 30000 // ms until the next attempt; the wait doubles
const PATIENCE = 15000 // assets that neither load nor fail must not leave the seats transparent
const FRAMES = 30 // failed frames in a row, about half a second, until the seats take over
const STEADY = 60000 // a host that drew this long starts again with the short wait

// load(): the module; up(module) and down(why): the host starts or stops drawing.
export function keepCore({ load, up, down, later = setTimeout, now = () => performance.now() }) {
  let core = null, live = false, wait = FIRST, failed = 0, since = 0
  const start = () => { if (live) return; live = true; failed = 0; since = now(); up(core) }
  const stop = why => { if (!live) return; live = false; down(why) }
  const again = go => { later(go, wait); wait = Math.min(LONGEST, wait * 2) }
  function open() {
    load().then(m => {
      core = m
      if (wait === FIRST) start() // at the beginning the seats wait for the host instead of drawing twice
      later(() => { if (!m.isReady()) stop('host init timed out') }, PATIENCE)
      return m.init()
    }).then(start).catch(e => { stop(e); again(open) })
  }
  open()
  return {
    drew() { failed = 0; if (wait > FIRST && now() - since > STEADY) wait = FIRST },
    // A single failed frame falls back to the seats; more in a row give the host a rest.
    missed(e) {
      if (++failed === 1) console.error(e)
      if (failed >= FRAMES) { stop(e); again(start) }
    },
  }
}
