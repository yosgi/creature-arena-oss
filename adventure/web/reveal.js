// Dialogue lines appear phrase by phrase, and a new line cannot be pressed away before there was
// time to read it. A line heard before shows at once.
const STEP = 42, REST = 450, SHORTEST = 1000, LONGEST = 2800
const heard = new Set()

// Reading length: Latin letters count less than Chinese characters.
const size = text => [...text].reduce((n, c) => n + (c.charCodeAt(0) < 0x2e80 ? .42 : 1), 0)
export const phrases = text => text.match(/[^，。！？；：、…,.!?;:\n]*(?:[，。！？；：、…,.!?;:\n」』”"’')）]+\s*|$)/g).filter(Boolean)
export const holdFor = text => Math.round(Math.min(LONGEST, Math.max(SHORTEST, size(text) * STEP + REST)))

// Fill el with the line and return how long (ms) it must stay: 0 when it was heard already.
export function reveal(el, text, known = heard.has(text)) {
  heard.add(text)
  el.textContent = ''
  if (known) {
    el.textContent = text
    return 0
  }
  const hold = holdFor(text), all = size(text) || 1
  let before = 0
  for (const phrase of phrases(text)) {
    const span = document.createElement('span')
    span.className = 'phrase'
    span.textContent = phrase
    span.style.animationDelay = Math.round(before / all * (hold - REST)) + 'ms'
    before += size(phrase)
    el.append(span)
  }
  return hold
}
export const forgetHeard = () => heard.clear()

// Buttons under a line stay dim until it may be left.
export function dim(root, hold) {
  root.classList.toggle('unread', hold > 0)
  root.style.setProperty('--hold', hold + 'ms')
}
