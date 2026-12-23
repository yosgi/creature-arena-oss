// The main thread's side of sprite_worker.js. Every promise resolves to null when the worker cannot
// do it (old browsers, failed script): callers then do the work themselves.
let worker, count = 0
const waiting = new Map()
export function baker() {
  if (worker !== undefined) return worker
  worker = null
  if (typeof Worker === 'undefined' || typeof OffscreenCanvas === 'undefined') return worker
  try {
    worker = new Worker(new URL('./sprite_worker.js', import.meta.url), { type: 'module' })
    worker.onmessage = ({ data }) => {
      const done = waiting.get(data.id)
      waiting.delete(data.id)
      if (data.error) console.warn('Sprite worker', data.error)
      done?.(data.error ? null : data)
    }
    worker.onerror = e => {
      console.warn('Sprite worker unavailable', e.message)
      worker?.terminate()
      worker = null
      for (const done of waiting.values()) done(null)
      waiting.clear()
    }
  } catch { worker = null }
  return worker
}
const ask = job => new Promise(resolve => {
  if (!baker()) return resolve(null)
  waiting.set(++count, resolve)
  worker.postMessage({ ...job, id: count })
})
export const measured = (sheet, w, h, n) => ask({ sheet, w, h, n })
export const bakedHut = (n, state) => ask({ hut: [n, state] }).then(r => r?.image || null)
export const bakedFlame = size => ask({ flame: size }).then(r => r?.image || null)
export const bakedTrainer = spec => ask({ trainer: spec }).then(r => r?.image || null)
export const bakedHouse = (name, w, h, rule) => ask({ house: [name, w, h, rule] }).then(r => r?.image || null)
