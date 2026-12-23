// Decides when a requested story mood starts and ends, with hysteresis so that the music does not
// flicker.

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
