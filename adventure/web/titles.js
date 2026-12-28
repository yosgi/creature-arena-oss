// Titles on entering a map: a card on the first visit to a map with a story (episode, title, hint,
// picture), a small tag on later visits or without a story. The server decides which and supplies
// the text (titles.py); this module decides when to show it and draws it.
//
// - Wait for the map to be drawn, and for menus, dialogue, battles and rewards to close.
// - Players can walk while it shows and skip it with the confirm key.
// - An opening dialogue that has just begun is held back (update returns true) until the card is
//   gone.
// - In couch play a merged view shares one card; split views show their own.
import { tr } from './i18n.js'

export const CARD_MS = 3400, TAG_MS = 2200, SETTLE_MS = 300
const OUT_MS = 320, JOIN_MS = 1900, AGAIN_MS = 60000, STUCK_MS = 15000

// In a merged view, when the partner shows (or just showed) the same card: 'share' theirs, 'skip',
// or '' to show your own.
export function together(mine, other, merged, now) {
  if (!merged || !other || other.zone !== mine.zone) return ''
  if (other.live && now < other.end + 1000) {
    if (!mine.start || other.start < mine.start || (other.start === mine.start && other.seat < mine.seat)) return 'share'
    return ''
  }
  return !mine.start && now - other.end < AGAIN_MS ? 'skip' : ''
}

export function createTitles({ send, beep, blocked, talking, drawn, names, table, ids, host, seat, place }) {
  let cur = null      // the one waiting or showing
  let last = null     // the last outdoor region visited
  let done = new Set(), told = 0, toldKey = ''
  let el = null, timer = 0

  const now = () => Date.now()
  const merged = () => !!document.body.dataset.half
  const board = () => {
    const h = host()
    return h ? (h.titleBoard ||= {}) : null
  }
  const other = () => board()?.[3 - seat()]
  function post() {
    const b = board()
    if (b && cur) b[seat()] = { zone: cur.zone, seat: seat(), start: cur.start, end: cur.end, live: cur.phase === 'show', skip: b[seat()]?.zone === cur.zone && b[seat()]?.skip }
  }
  function tell(what, z) {
    const key = what + z
    if (key === toldKey && now() - told < 1800) return
    toldKey = key
    told = now()
    send('title', [what, ids()[z]])
  }

  function begin(z, card, n) {
    cur = { zone: z, card, n, phase: 'wait', since: now(), start: 0, end: 0, held: 0 }
    timer ||= setInterval(step, 60)
  }
  function drop() {
    if (cur?.phase === 'show') hide()
    const b = board()
    if (b?.[seat()]) b[seat()].live = false
    cur = null
    clearInterval(timer)
    timer = 0
  }
  function finish() {
    if (!cur) return
    const { zone, card } = cur
    drop()
    if (card) {
      done.add(zone)
      tell('seen', zone)
    }
  }

  function step() {
    if (!cur) return
    const t = now()
    if (cur.phase === 'share') {
      const o = other()
      if (!o?.live || o.zone !== cur.zone || t > o.end + 1000) finish()
      return
    }
    if (cur.phase === 'wait') {
      if (!drawn() || blocked()) {
        cur.clear = 0
        // A tag that waits too long is dropped; a card waits as long as needed.
        if (!cur.card && t - cur.since > 5000) finish()
        return
      }
      cur.clear ||= t
      if (t - cur.clear < SETTLE_MS) return
    } else if (blocked()) {
      // A battle, menu or other dialogue opened: make way. A card interrupted at once is shown
      // again later.
      if (cur.card && t - cur.start < 800) {
        const { zone, n } = cur
        drop()
        return begin(zone, true, n)
      }
      return finish()
    }
    const o = other(), way = together({ ...cur, seat: seat() }, o, merged(), t)
    if (way === 'skip') return finish()
    if (way === 'share') {
      if (cur.phase === 'show') hide()
      // Whoever joins late gets enough time to read.
      if (!cur.start) o.end = Math.max(o.end, t + JOIN_MS)
      cur.phase = 'share'
      return
    }
    if (cur.phase === 'wait') {
      cur.phase = 'show'
      cur.start = t
      cur.end = t + (cur.card ? CARD_MS : TAG_MS)
      const b = board()
      if (b) delete b[seat()]
      post()
      paint()
      if (cur.card) beep('episode')
      return
    }
    const mine = board()?.[seat()]
    if (mine) cur.end = Math.max(cur.end, mine.end)
    if (mine?.skip || t >= cur.end) finish()
  }

  function paint() {
    hide(true)
    const z = cur.zone, info = table()?.[z], name = names(z)
    el = document.createElement('div')
    el.id = cur.card ? 'episodeCard' : 'mapTag'
    el.setAttribute('role', 'status')
    if (cur.card) {
      const draw = SCENES[info.art]
      el.innerHTML = '<div class="epPaper"><div class="epPic" aria-hidden="true"><canvas width="' + PIC_W + '" height="' + PIC_H + '"></canvas></div>' +
        '<div class="epText"><small></small><strong></strong><p></p></div></div>'
      if (draw) picture(el.querySelector('canvas'), draw)
      else el.querySelector('.epPic').remove()
      el.querySelector('small').textContent = tr('第 {n} 话　{name}', { n: cur.n, name })
      const title = el.querySelector('strong')
      title.setAttribute('aria-label', info.title)
      // Letters are about half as wide as Chinese characters.
      const latin = !/[\u3400-\u9fff]/.test(info.title)
      title.style.setProperty('--n', latin ? Math.ceil(info.title.length / 2) : info.title.length)
      // Written character by character, with slightly varying size and angle, like handwriting.
      // Letters of one word stay on one line.
      let word = title
      ;[...info.title].forEach((ch, i) => {
        if (ch === ' ') return title.append(ch)
        if (latin && (!i || info.title[i - 1] === ' ')) {
          word = document.createElement('span')
          word.className = 'epWord'
          title.append(word)
        }
        const s = document.createElement('span')
        s.textContent = ch
        s.setAttribute('aria-hidden', 'true')
        s.style.setProperty('--tilt', [-5, 3, -2, 6, -4, 2, 5, -3][(i + z) % 8] + 'deg')
        s.style.setProperty('--lift', [0, -4, 2, -2, 3, -3, 1, -1][(i * 3 + z) % 8] / 60 + 'em')
        s.style.animationDelay = 160 + i * (latin ? 25 : 45) + 'ms'
        word.append(s)
      })
      el.querySelector('p').textContent = info.hint
      document.body.dataset.episode = '1'
    } else {
      el.append(name)
      if (info && !cur.over) {
        const s = document.createElement('small')
        s.textContent = tr('《{title}》', { title: info.title })
        el.append(s)
      }
    }
    ;(document.getElementById('game') || document.body).append(el)
    if (cur.card) place?.(el)
  }
  function hide(now) {
    const old = el
    el = null
    delete document.body.dataset.episode
    if (!old) return
    if (now) return old.remove()
    old.classList.add('out')
    setTimeout(() => old.remove(), OUT_MS)
  }

  return {
    // A new region was received but its map is not loaded: ask the server to hold the opening
    // dialogue.
    arrive(z, title) {
      if (title?.[1] && !done.has(z)) tell('hold', z)
    },
    // Called with every state once the map is loaded. True: do not show this dialogue yet.
    update(z, title, point) {
      if (z >= names.outdoors()) {
        if (cur) drop()
        return false
      }
      const first = !!title?.[1] && !!table()?.[z]
      if (cur && cur.zone !== z) drop()
      if (first && done.has(z)) tell('seen', z) // the server missed it (a battle, for example): report again
      const card = first && !done.has(z)
      if (!cur && (card || last !== z)) {
        begin(z, card, title?.[0] || 1)
        cur.over = !!title?.[2]
      }
      last = z
      if (!cur?.card) return false
      tell('hold', z)
      // The card has not shown but the dialogue is open: let the dialogue finish.
      if (!point || (cur.phase === 'wait' && talking())) return false
      cur.held ||= now()
      if (cur.phase === 'wait' && now() - cur.held > STUCK_MS) {
        finish()
        return false
      }
      return true
    },
    // The confirm key, or an interaction, puts the card away. True if there was one.
    skip() {
      if (!cur?.card || !['show', 'share'].includes(cur.phase)) return false
      if (cur.phase === 'share') {
        const o = other()
        if (o) o.skip = true
      }
      finish()
      return true
    },
    reset() {
      drop()
      hide(true)
      last = null
      done = new Set()
      toldKey = ''
    },
  }
}

// ---- Pictures: 72x48 pixels, a hint of the story without its ending ----
export const PIC_W = 72, PIC_H = 48
function picture(canvas, draw) {
  const g = canvas.getContext('2d')
  const r = (x, y, w, h, c) => { g.fillStyle = c; g.fillRect(x, y, w, h) }
  // A rounded blob, indented row by row.
  const blob = (x, y, w, h, c) => {
    for (let i = 0; i < h; i++) {
      const k = (i + .5) / h * 2 - 1, half = Math.round(Math.sqrt(1 - k * k) * w / 2)
      r(x + Math.round(w / 2) - half, y + i, half * 2, 1, c)
    }
  }
  // Bands of colour from top to bottom.
  const bands = (...rows) => rows.forEach(([y, c], i) => r(0, y, PIC_W, (rows[i + 1]?.[0] ?? PIC_H) - y, c))
  // A small figure: hat, face, body.
  const kid = (x, y, hat, coat) => { r(x, y, 5, 2, hat); r(x + 1, y + 2, 4, 2, '#f0c69a'); r(x, y + 4, 5, 4, coat); r(x, y + 8, 2, 1, '#3a3440'); r(x + 3, y + 8, 2, 1, '#3a3440') }
  draw({ r, blob, bands, kid, g })
}
const SCENES = {
  // The lighthouse at dusk, a shadow below looking out to sea.
  lighthouse({ r, blob, bands }) {
    bands([0, '#4a5a8c'], [9, '#8a6f9c'], [17, '#d98f83'], [24, '#f4bd7c'], [29, '#3f7f9d'], [35, '#357090'], [42, '#2c5f7e'])
    r(44, 27, 14, 2, '#ffe3a0'); r(47, 31, 9, 1, '#f4c98c'); r(43, 34, 12, 1, '#d9b08c'); r(50, 38, 8, 1, '#a99a96')
    g3(r, 0, 38, 34, '#4c6b4a', '#5d8054')
    for (let i = 0; i < 22; i++) r(10 - Math.floor(i / 8), 15 + i, 9 + Math.floor(i / 8) * 2, 1, i % 11 < 5 ? '#f4eee0' : '#cf5a4c')
    r(9, 13, 11, 2, '#46424f'); r(11, 8, 7, 5, '#ffe58a'); r(10, 6, 9, 2, '#cf5a4c'); r(13, 4, 3, 2, '#cf5a4c')
    for (let i = 0; i < 26; i++) r(18 + i, 9 - Math.floor(i / 9), 1, 3 + Math.floor(i / 9) * 2, 'rgba(255,240,170,' + (.62 - i * .02) + ')')
    // The shadow: long neck, two horns, a light at the tail.
    const d = '#2d2f42'
    r(27, 26, 3, 6, d); r(27, 24, 5, 3, d); r(26, 22, 1, 3, d); r(29, 22, 1, 2, d); blob(24, 30, 8, 8, d); r(21, 34, 4, 2, d); r(20, 32, 2, 2, '#ff9b6a'); r(25, 37, 2, 2, d); r(29, 37, 2, 2, d)
  },
  // A snoring "hill" in the middle of the road, a flour cart that cannot pass.
  sleeper({ r, blob, bands }) {
    bands([0, '#8ccbe0'], [12, '#a9dbe3'], [20, '#8fbf6a'], [27, '#7fb35f'])
    blob(6, 5, 14, 5, '#eef8f4'); blob(50, 3, 16, 5, '#eef8f4')
    r(57, 10, 5, 12, '#efe3c8'); r(56, 8, 7, 3, '#b5604a'); r(58, 1, 2, 16, '#8f6b49'); r(51, 8, 16, 2, '#8f6b49')
    r(0, 32, 72, 11, '#dcb878'); r(0, 32, 72, 1, '#c79f62'); r(0, 42, 72, 1, '#c79f62')
    blob(14, 13, 38, 29, '#2f5a6b'); blob(19, 18, 28, 22, '#efe0bd'); blob(25, 12, 16, 10, '#2f5a6b'); blob(27, 14, 12, 8, '#efe0bd')
    r(29, 17, 3, 1, '#2f3c46'); r(34, 17, 3, 1, '#2f3c46'); r(31, 20, 4, 1, '#8b5b4a'); r(25, 10, 3, 3, '#2f5a6b'); r(38, 10, 3, 3, '#2f5a6b')
    r(43, 9, 4, 1, '#fff'); r(45, 10, 1, 1, '#fff'); r(44, 11, 1, 1, '#fff'); r(43, 12, 4, 1, '#fff'); r(49, 4, 3, 1, '#fff'); r(50, 5, 1, 1, '#fff'); r(49, 6, 3, 1, '#fff')
    r(57, 33, 10, 5, '#a06c43'); r(58, 30, 4, 3, '#f3ecda'); r(62, 31, 4, 2, '#e4d9c2'); r(58, 38, 3, 3, '#4b3a34'); r(64, 38, 3, 3, '#4b3a34')
  },
  // The lamb asleep on hay at night, its bell askew.
  lamb({ r, blob, bands }) {
    bands([0, '#8d5f42'], [30, '#7a5037'])
    for (let x = 0; x < 72; x += 12) r(x, 0, 1, 34, '#6f4934')
    r(46, 5, 15, 12, '#5a3c2e'); r(48, 7, 11, 8, '#26395c'); r(55, 8, 3, 3, '#ffeaa8'); r(53, 7, 1, 8, '#5a3c2e')
    blob(6, 29, 60, 22, '#e0b552'); for (let i = 0; i < 14; i++) r(9 + i * 4, 32 + (i * 5) % 11, 3, 1, i % 2 ? '#f4d27a' : '#bf9340')
    blob(19, 17, 28, 19, '#f6edd2'); blob(17, 20, 9, 9, '#f6edd2'); blob(39, 18, 10, 11, '#fff7e0'); blob(26, 14, 14, 9, '#fff7e0')
    blob(12, 23, 12, 10, '#4d78a8'); r(14, 28, 3, 1, '#1f2c44'); r(19, 28, 3, 1, '#1f2c44'); r(9, 24, 4, 3, '#3d6592'); blob(48, 28, 5, 5, '#f2c84f')
    r(28, 34, 4, 3, '#4d78a8'); r(39, 34, 4, 3, '#4d78a8')
    r(23, 9, 4, 1, '#fff'); r(25, 10, 1, 1, '#fff'); r(24, 11, 1, 1, '#fff'); r(23, 12, 4, 1, '#fff'); r(30, 4, 3, 1, '#fff'); r(31, 5, 1, 1, '#fff'); r(30, 6, 3, 1, '#fff')
    blob(56, 32, 8, 7, '#f0c23c'); r(59, 31, 2, 1, '#a97c22'); r(59, 38, 2, 2, '#a97c22')
  },
  // The lake in rain, a figure in the mist, an old net by the shore.
  lake({ r, blob, bands }) {
    bands([0, '#5f7f9c'], [10, '#7899ae'], [17, '#46697f'], [22, '#3b7f96'], [32, '#33708a'], [40, '#2b5f78'])
    blob(-6, 9, 32, 14, '#3f6272'); blob(44, 7, 38, 16, '#3f6272'); r(0, 19, 72, 3, '#4f7f90')
    blob(22, 26, 30, 7, '#5d8a72')
    const s = '#d8f1f4', m = '#7ec6d8', p = '#8d6bb8'
    r(30, 17, 13, 6, m); r(30, 22, 2, 7, m); r(34, 22, 2, 6, m); r(38, 22, 2, 6, m); r(41, 22, 2, 7, m); r(27, 12, 6, 6, m); r(26, 14, 2, 2, m)
    r(33, 14, 11, 4, p); r(41, 11, 5, 4, p); r(45, 9, 3, 3, p); r(29, 7, 1, 5, s); r(27, 8, 5, 1, s); r(28, 6, 1, 2, s); r(31, 6, 1, 2, s); r(27, 14, 1, 1, '#d5484e'); r(43, 19, 6, 1, s); r(47, 17, 4, 1, s)
    r(26, 24, 26, 1, 'rgba(230,246,248,.55)'); r(18, 21, 20, 1, 'rgba(230,246,248,.4)'); r(36, 28, 24, 1, 'rgba(230,246,248,.4)')
    for (let i = 0; i < 26; i++) r((i * 17) % 71, (i * 11) % 40, 1, 3, 'rgba(214,236,246,.55)')
    for (let i = 0; i < 5; i++) { r(4 + i * 4, 37, 1, 8, '#c4b48e'); r(3, 37 + i * 2, 19, 1, '#a99a76') }
    r(14, 40, 4, 2, '#8a6a4a'); r(8, 43, 3, 2, '#b45a4c')
  },
  // The bridge in thick fog, one person at each end.
  fog({ r, blob, bands, kid }) {
    bands([0, '#8fa6ab'], [14, '#9fb4b4'], [26, '#7f9c98'], [34, '#6f9390'])
    for (const [x, h, c] of [[2, 24, '#66847f'], [12, 19, '#7d9994'], [52, 20, '#7d9994'], [61, 26, '#66847f'], [40, 14, '#8da6a2'], [27, 15, '#8da6a2']]) for (let i = 0; i < h; i++) r(x + 4 - Math.floor(i * 5 / h), 30 - h + i, 1 + Math.floor(i * 5 / h) * 2, 1, c)
    r(0, 34, 72, 5, '#9a7350'); r(0, 34, 72, 1, '#b98d64'); for (let x = 3; x < 72; x += 7) r(x, 34, 1, 5, '#7b5a40')
    r(0, 29, 72, 1, '#86644a'); for (let x = 2; x < 72; x += 11) r(x, 27, 2, 8, '#86644a')
    kid(15, 26, '#d5484e', '#b23c44'); kid(52, 26, '#3fa79a', '#2f7f86')
    for (const [x, y, w, h, a] of [[-8, 20, 44, 8, .5], [30, 24, 46, 9, .5], [22, 12, 30, 7, .4], [20, 28, 32, 11, .72], [-6, 38, 50, 8, .55], [34, 40, 46, 8, .55]]) blob(x, y, w, h, 'rgba(232,240,238,' + a + ')')
  },
  // The fishing village burning at night, a long shadow standing in the sea.
  fire({ r, blob, bands }) {
    bands([0, '#2b2540'], [10, '#54304a'], [18, '#93423f'], [25, '#cf6a3c'], [29, '#2a4660'], [37, '#233c55'])
    const d = '#1d3350', e = '#2d4f74'
    blob(4, 21, 16, 14, d); r(9, 8, 6, 20, d); blob(5, 3, 15, 10, d); r(16, 8, 6, 3, d); r(2, 5, 4, 2, d); r(9, 0, 2, 4, d); r(13, 0, 2, 4, d); r(10, 12, 3, 14, e); r(15, 6, 2, 1, '#ff5a4a'); r(18, 11, 4, 1, '#efe6d2')
    r(0, 32, 26, 2, '#3f6686'); r(3, 36, 18, 1, '#3f6686')
    r(28, 33, 44, 15, '#4b3a3c'); r(28, 33, 44, 1, '#6c4c44')
    for (const [x, y] of [[31, 23], [46, 20], [60, 24]]) { r(x, y, 10, 11, '#2c2230'); for (let i = 0; i < 5; i++) r(x - 2 + i, y - 1 - i, 14 - i * 2, 1, '#3a2a34'); r(x + 3, y + 3, 4, 4, '#ffb84a') }
    const flame = (x, y, k) => { blob(x, y, 7 * k, 11 * k, '#ef6a34'); blob(x + k, y + 4 * k, 5 * k, 7 * k, '#ffb03f'); blob(x + 2 * k, y + 7 * k, 3 * k, 4 * k, '#fff0a0') }
    flame(32, 9, 1); flame(47, 4, 1.3); flame(62, 11, 1)
    for (let i = 0; i < 14; i++) r(28 + (i * 13) % 43, 2 + (i * 7) % 18, 1, 1, i % 2 ? '#ffd27a' : '#ff8a4a')
    r(30, 41, 14, 1, '#d9783f'); r(52, 44, 12, 1, '#d9783f')
  },
  // A village at dusk: the houses cast shadows, the people none.
  village({ r, blob, bands }) {
    bands([0, '#c9738a'], [8, '#e8927a'], [16, '#f7bb79'], [23, '#a8584a'], [28, '#c98a5c'])
    blob(30, 8, 14, 14, '#fff0b8'); blob(-10, 15, 42, 20, '#8f4a48'); blob(38, 13, 46, 24, '#8f4a48'); r(0, 28, 72, 20, '#c98a5c')
    for (const [x, w, c] of [[4, 15, '#a34b41'], [26, 13, '#8c4440'], [53, 15, '#a34b41']]) {
      r(x + 3, 33, w + 8, 3, '#8e5a46'); r(x, 20, w, 14, '#e6c9a0')
      for (let i = 0; i < 6; i++) r(x - 2 + i, 20 - i, w + 4 - i * 2, 1, c)
      r(x + 2, 24, 4, 4, '#ffe07a'); r(x + w - 5, 26, 4, 8, '#7a4a3a')
    }
    r(17, 12, 1, 6, '#6d4038'); for (let i = 0; i < 7; i++) r(19 + i * 5, 17 + [0, 1, 2, 2, 2, 1, 0][i], 2, 2, '#ffe9a0')
    // An old woman with a flower basket and a child, nothing at their feet.
    r(38, 33, 5, 3, '#ece4dc'); r(38, 36, 5, 2, '#eebf96'); r(37, 38, 7, 6, '#9a5a78'); r(44, 39, 4, 3, '#a9743f'); r(44, 37, 2, 2, '#ff8fa0'); r(46, 37, 2, 2, '#fff2a0')
    r(20, 37, 4, 2, '#5a3a34'); r(20, 39, 4, 2, '#eebf96'); r(19, 41, 6, 4, '#5f8f8a')
    r(54, 42, 9, 2, '#8e5a46'); r(57, 36, 3, 7, '#6f6a72')
  },
  // The old school at night: eyes and a grin in one window.
  school({ r, blob, bands }) {
    bands([0, '#1f2a4a'], [14, '#2b3a5e'], [26, '#38496a'], [38, '#2d4a48'])
    blob(55, 3, 11, 11, '#fff1b4'); blob(52, 2, 10, 10, '#1f2a4a')
    for (const x of [-2, 60]) for (let i = 0; i < 26; i++) r(x + 6 - Math.floor(i / 4), 13 + i, 1 + Math.floor(i / 4) * 2, 1, '#1c2f3c')
    r(12, 16, 48, 24, '#6d5a5c'); r(12, 27, 48, 1, '#574649'); for (let i = 0; i < 6; i++) r(9 + i, 16 - i, 54 - i * 2, 1, '#463c50')
    r(32, 5, 8, 8, '#6d5a5c'); r(31, 4, 10, 2, '#463c50'); r(34, 7, 4, 4, '#1f2a4a'); blob(34, 7, 4, 4, '#e0b64a')
    for (const x of [16, 25, 43, 52]) for (const y of [18, 30]) { r(x, y, 6, 6, '#241f33'); r(x + 3, y, 1, 6, '#574649') }
    r(33, 30, 7, 10, '#3f6f92'); r(38, 35, 1, 1, '#e8d08a')
    // The one in the window.
    r(43, 18, 6, 6, '#6b3f96'); r(43, 18, 1, 1, '#241f33'); r(48, 18, 1, 1, '#241f33'); r(44, 20, 1, 1, '#ff5a5a'); r(47, 20, 1, 1, '#ff5a5a'); r(44, 22, 4, 1, '#fff')
    r(0, 40, 72, 8, '#2d4a48'); r(32, 40, 9, 8, '#59604f')
    // A shadow with long ears on the ground, and nobody it belongs to.
    blob(10, 42, 14, 5, '#182a30'); r(22, 41, 3, 2, '#182a30'); r(22, 45, 3, 1, '#182a30')
  },
  // An afternoon in Maple Bridge: the small train steams past the Ferris wheel, two children wave.
  train({ r, blob, bands, kid }) {
    bands([0, '#8fcbe2'], [12, '#b7dfe6'], [21, '#f6d9a4'], [27, '#c9a45f'])
    blob(4, 4, 15, 5, '#f4fbfb'); blob(10, 2, 9, 5, '#f4fbfb')
    // Ferris wheel
    for (let i = 0; i < 28; i++) { const a = i / 28 * Math.PI * 2; r(56 + Math.round(Math.cos(a) * 11), 13 + Math.round(Math.sin(a) * 11), 1, 1, '#fff6e0') }
    for (let i = 0; i < 9; i++) { r(56 - i, 13 + i, 1, 1, '#e9d3b4'); r(56 + i, 13 + i, 1, 1, '#e9d3b4'); r(56 - i, 13 - i, 1, 1, '#e9d3b4'); r(56 + i, 13 - i, 1, 1, '#e9d3b4') }
    for (let i = 0; i < 8; i++) { const a = i / 8 * Math.PI * 2 + .2; r(55 + Math.round(Math.cos(a) * 11), 13 + Math.round(Math.sin(a) * 11), 3, 3, ['#d5484e', '#f0b43f', '#3fa79a', '#5a86c9'][i % 4]) }
    for (let i = 0; i < 14; i++) { r(55 - Math.floor(i / 2), 14 + i, 1, 1, '#8b5b4a'); r(57 + Math.floor(i / 2), 14 + i, 1, 1, '#8b5b4a') }
    // maples and roofs
    for (const [x, y, w, h, c] of [[-6, 9, 20, 18, '#c8452f'], [6, 14, 16, 13, '#e07a2f'], [27, 14, 14, 12, '#d9582f'], [63, 15, 16, 13, '#c8452f']]) { r(x + Math.floor(w / 2) - 1, y + h - 3, 2, 8, '#6a4430'); blob(x, y, w, h, c); blob(x + 3, y + 2, w - 9, h - 8, '#f2a344') }
    r(20, 20, 9, 9, '#f3e2c2'); for (let i = 0; i < 5; i++) r(18 + i, 20 - i, 13 - i * 2, 1, '#7d4a5a'); r(23, 24, 3, 5, '#7a4a3a')
    // rails
    r(0, 39, 72, 9, '#b98f55'); for (let x = 1; x < 72; x += 5) r(x, 40, 3, 3, '#7b5638'); r(0, 40, 72, 1, '#6b6f7a')
    // engine and two carriages
    r(44, 28, 7, 10, '#b83a3a'); r(45, 30, 5, 4, '#bfe6e0'); r(43, 27, 9, 1, '#5a2730'); r(51, 32, 11, 6, '#d5484e'); r(51, 32, 11, 1, '#f2867a'); r(57, 28, 3, 4, '#46424f'); r(56, 27, 5, 1, '#46424f'); r(62, 34, 2, 3, '#f0c23c')
    for (const [x, c] of [[26, '#3fa79a'], [8, '#e0a83a']]) { r(x, 31, 15, 7, c); r(x, 30, 15, 1, '#fff2d0'); for (const k of [2, 6, 10]) r(x + k, 32, 3, 3, '#fff4c4'); r(x + 15, 36, 3, 1, '#46424f') }
    for (const x of [10, 18, 28, 36, 45, 52, 58]) blob(x, 37, 4, 4, '#3a3440')
    blob(56, 22, 6, 5, '#ffffff'); blob(50, 18, 8, 6, '#f4f7f6'); blob(42, 15, 8, 5, '#eaf1f1')
    kid(3, 39, '#d5484e', '#b23c44'); kid(10, 40, '#3fa79a', '#2f7f86'); r(8, 39, 1, 3, '#f0c69a')
    for (const [x, y] of [[16, 8], [33, 6], [40, 25], [22, 44], [47, 45], [66, 42], [5, 30]]) r(x, y, 2, 1, x % 2 ? '#e8642f' : '#f2b34a')
  },
  // The broken bridge: an old man here, a row of snowmen over there.
  bridge({ r, blob, bands }) {
    bands([0, '#9cc4de'], [12, '#bcd9e8'], [22, '#d5e8ee'])
    for (let i = 0; i < 16; i++) { r(18 - i, 7 + i, 1 + i * 2, 1, i < 5 ? '#fff' : '#8fabc0'); r(52 - i, 4 + i, 1 + i * 2, 1, i < 6 ? '#fff' : '#9db7ca') }
    r(0, 28, 25, 20, '#7d8ea0'); r(47, 28, 25, 20, '#7d8ea0'); r(0, 27, 26, 4, '#fff'); r(46, 27, 26, 4, '#fff')
    r(25, 31, 22, 17, '#4a6076'); r(24, 40, 24, 3, 'rgba(225,238,244,.5)'); r(26, 44, 20, 4, 'rgba(225,238,244,.7)'); r(22, 34, 2, 14, '#66788a'); r(48, 34, 2, 14, '#66788a')
    r(17, 26, 13, 2, '#a5764a'); r(29, 27, 2, 2, '#a5764a'); r(44, 26, 12, 2, '#a5764a'); r(42, 28, 2, 2, '#a5764a')
    r(19, 20, 2, 7, '#7b5638'); r(27, 20, 2, 7, '#7b5638'); r(45, 20, 2, 7, '#7b5638'); r(20, 21, 8, 1, '#e3cf9c'); r(29, 22, 2, 2, '#e3cf9c'); r(30, 24, 1, 4, '#e3cf9c'); r(43, 22, 2, 1, '#e3cf9c'); r(42, 23, 1, 5, '#e3cf9c')
    r(8, 18, 5, 2, '#8a6248'); r(8, 20, 5, 2, '#eebf96'); r(8, 22, 5, 1, '#fff'); r(7, 23, 7, 5, '#5c7352'); r(15, 20, 1, 8, '#7b5638')
    for (const x of [50, 57, 64]) { blob(x, 22, 7, 7, '#fff'); blob(x + 1, 17, 5, 6, '#fff'); r(x + 2, 19, 1, 1, '#3a4656'); r(x + 4, 19, 1, 1, '#3a4656'); r(x + 3, 20, 2, 1, '#ee8a3c'); r(x + 1, 22, 5, 1, ['#d5484e', '#3f8fb0', '#e0b040'][(x - 50) / 7]); r(x, 28, 7, 1, '#cfe0ea') }
    for (let i = 0; i < 22; i++) r((i * 19) % 72, (i * 13) % 46, 1, 1, '#fff')
  },
}
// Grass with an uneven upper edge.
function g3(r, x, y, w, c, top) {
  r(x, y, w, PIC_H - y, c)
  for (let i = 0; i < w; i += 3) r(x + i, y - (i * 7 % 3 ? 1 : 0), 3, 1, top)
  r(x, y, w, 1, top)
}
export const sceneNames = Object.keys(SCENES)
export const drawScene = (canvas, name) => picture(canvas, SCENES[name])
