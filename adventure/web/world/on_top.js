// What is written over the picture but belongs to somebody in it: name tags, the signs above people,
// the marks above whoever is to be met. It is said where the person is drawn, among everything sorted
// by height, and painted once all of that and the light are done, so that no furniture, lamp or
// passer-by covers it and it is as clear at night as by day.
let canvas = null, waiting = []

// Once per view. Whatever a frame that broke off left behind is forgotten.
export function begin(c) { canvas = c; waiting.length = 0 }
// draw() runs later with the transform and alpha of now. Outside a view, on another canvas or while
// the texts are being painted it runs at once.
// level: SIGNS, then the NAMES of the trainers, then what somebody SAYS: a name never lies on the words.
export const SIGNS = 0, NAMES = 1, SAYS = 2
export function onTop(c, draw, level = SIGNS) {
  if (!canvas || c !== canvas) return draw()
  waiting.push([c.getTransform(), c.globalAlpha, draw, +level])
}
export function paint(c) {
  if (!canvas || c !== canvas) return
  canvas = null
  const list = [SIGNS, NAMES, SAYS].flatMap(level => waiting.filter(q => q[3] === level))
  waiting = []
  for (const [at, alpha, draw] of list) {
    c.save()
    c.setTransform(at)
    c.globalAlpha = alpha
    try { draw() } finally { c.restore() }
  }
}
