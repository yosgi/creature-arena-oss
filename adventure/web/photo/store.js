// Where pictures are kept. A local game saves them as files beside its saves (transport/photos.py);
// anywhere else they stay in this browser (IndexedDB).
import { tr } from '../i18n.js'

const HEAD = { 'Content-Type': 'application/octet-stream' }
export const MOST_HERE = 200 // pictures kept in the browser
const WHY = {
  full: tr('相册满了，先删掉几张再拍吧。'), disk: tr('电脑的空间不够了，照片没有存下来。'), big: tr('这张照片太大，没有存下来。'),
}
export const reason = error => WHY[error?.code] || tr('照片没有存下来，再拍一次试试。')
class StoreError extends Error {
  constructor(code) { super(code); this.code = code }
}

// Body of an upload: length of the facts and of the thumbnail, the facts as JSON, both JPEGs.
export function pack(meta, thumb, photo) {
  const facts = new TextEncoder().encode(JSON.stringify(meta)), head = new DataView(new ArrayBuffer(8))
  head.setUint32(0, facts.length)
  head.setUint32(4, thumb.size)
  return new Blob([head, facts, thumb, photo])
}
async function ask(path = '', options = {}) {
  let reply
  try { reply = await fetch('./photos' + path, options) } catch { throw new StoreError('lost') }
  const data = await reply.json().catch(() => ({}))
  if (!reply.ok) throw new StoreError(data.error || 'lost')
  return data
}
const files = folder => ({
  save: async (meta, thumb, photo) => (await ask('', { method: 'POST', headers: HEAD, body: pack(meta, thumb, photo) })).id,
  list: async () => (await ask()).photos,
  remove: id => ask('/' + id, { method: 'DELETE' }),
  // Pictures load and decode off the page's thread, and only when scrolled into view.
  picture(id, thumb) {
    const el = new Image()
    el.decoding = 'async'
    if (thumb) el.loading = 'lazy'
    el.src = './photos/' + id + (thumb ? '.thumb' : '.jpg')
    return el
  },
  openFolder: folder ? () => ask('/folder', { method: 'POST' }) : null,
})

const wait = request => new Promise((resolve, reject) => {
  request.onsuccess = () => resolve(request.result)
  request.onerror = () => reject(request.error)
})
let opened = null
function database() {
  opened ||= new Promise((resolve, reject) => {
    const request = indexedDB.open('adventure-album', 1)
    // Facts and thumbnails apart from the pictures, so that listing never reads those.
    request.onupgradeneeded = () => { request.result.createObjectStore('facts', { keyPath: 'id' }); request.result.createObjectStore('photos') }
    request.onsuccess = () => resolve(request.result)
    request.onerror = () => reject(request.error)
  }).catch(e => { opened = null; throw e })
  return opened
}
async function change(run) {
  const tx = (await database()).transaction(['facts', 'photos'], 'readwrite')
  await new Promise((resolve, reject) => {
    tx.oncomplete = resolve
    tx.onabort = tx.onerror = () => reject(tx.error?.name === 'QuotaExceededError' ? new StoreError('full') : tx.error || new StoreError('lost'))
    run(tx.objectStore('facts'), tx.objectStore('photos'))
  })
}
const read = async (store, run) => wait(run((await database()).transaction(store).objectStore(store)))
const browser = {
  async save(meta, thumb, photo) {
    if (await read('facts', s => s.count()) >= MOST_HERE) throw new StoreError('full')
    const at = new Date().toISOString(), id = at.replace(/[-:.]/g, '') + '-' + Math.random().toString(16).slice(2, 10)
    await change((facts, photos) => { facts.add({ id, at, ...meta, thumb }); photos.add(photo, id) })
    return id
  },
  list: async () => (await read('facts', s => s.getAll())).reverse(),
  remove: id => change((facts, photos) => { facts.delete(id); photos.delete(id) }),
  // blob: addresses are not allowed for images here, so draw them.
  picture(id, thumb) {
    const el = document.createElement('canvas')
    const load = async () => {
      const blob = thumb ? (await read('facts', s => s.get(id)))?.thumb : await read('photos', s => s.get(id))
      if (!blob) return
      const bitmap = await createImageBitmap(blob)
      el.width = bitmap.width
      el.height = bitmap.height
      el.getContext('2d').drawImage(bitmap, 0, 0)
      bitmap.close()
    }
    if (!thumb) load().catch(() => {})
    else new IntersectionObserver((seen, watch) => {
      if (!seen.some(s => s.isIntersecting)) return
      watch.disconnect()
      load().catch(() => {})
    }, { rootMargin: '200px' }).observe(el)
    return el
  },
  openFolder: null,
}
let chosen = null
export function store() {
  chosen ||= fetch('./info.json').then(r => r.json()).then(info => (info.photos ? files(info.photos === 'folder') : browser))
    .catch(() => { chosen = null; return browser })
  return chosen
}
