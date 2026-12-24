// Where a box of the page lies, measured seldom.
const EVERY = 250, SLIDES = 450 // ms
// find: () => the open box or null. Returns [[left, top, right, bottom]] in CSS pixels, or [].
// Measured while another box slides in, then four times a second.
export function boxPlace(find) {
  let el = null, at = -1e9, since = 0, out = []
  return () => {
    const now = performance.now(), open = find()
    if (open === el && (!open || now - at < EVERY && now - since > SLIDES)) return out
    if (open !== el) since = now
    el = open
    at = now
    const r = open?.getBoundingClientRect()
    return out = r?.width && r.height ? [[r.left, r.top, r.right, r.bottom]] : []
  }
}
