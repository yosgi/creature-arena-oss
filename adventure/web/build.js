// Build id handshake. The server sends its build id on joining and this page compares it with its
// own from info.json. A mismatch means this page runs old code (it reconnected after a server
// restart, or the server was deployed before the web files): stop processing game data, say so and
// reload. Each server build causes one immediate reload, remembered in sessionStorage; if it still
// differs, the web files are not deployed yet, so retry after 15, 30, 60, 120 and 240 seconds. See
// build_id.py for where the ids come from.
import { tr } from './i18n.js'
export const KEY = 'prologue.reload.'
export const BACKOFF = [15, 30, 60, 120, 240]

// Decide what to do, without side effects beyond store, a sessionStorage-like { getItem, setItem }
// whose failures are ignored. Returns { action: 'ok' }, { action: 'reload', text, delay: 0 } or {
// action: 'wait', text, delay: ms }.
export function decide(client, server, store) {
  if (!server || !client || server === client) return { action: 'ok' }
  const key = KEY + server
  let tries = 0
  try {
    tries = Math.max(0, parseInt(store.getItem(key) || '0', 10) || 0)
    store.setItem(key, String(tries + 1))
  } catch {
    // Without storage there is no memory of earlier reloads: assume there was one and back off,
    // never loop.
    tries = 1
  }
  if (tries === 0) return { action: 'reload', text: tr('游戏已更新，正在刷新…'), delay: 0 }
  return { action: 'wait', text: tr('更新中，请稍候'), delay: BACKOFF[Math.min(tries - 1, BACKOFF.length - 1)] * 1000 }
}

// A match clears the counter, so the next deployment can reload at once again.
export function settle(server, store) {
  try { if (server) store?.removeItem(KEY + server) } catch {}
}

// Which page to reload: in couch play the whole couch.html, since couch.js may be outdated too.
export function reloadTarget(win) {
  try { if (win.top && win.top !== win && win.top.location.origin === win.location.origin) return win.top }
  catch {}
  return win
}
