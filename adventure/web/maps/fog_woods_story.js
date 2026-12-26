// Things of easter egg 6 on the misty bridge (stories/fog_dream.py). Pure drawing: this file also runs in
// terrain_worker.js. `only`: the fox has taken the comb home, and a new green leaf lies where it was.
function leaf({ art }, x, y) {
  art.oval(x, y + 1, 6, 2, '#1426343a')
  art.oval(x, y - 1, 5, 2.6, '#3f7a3a'); art.oval(x - .5, y - 1.5, 4, 1.9, '#8fd06a')
  art.line(x - 4, y, x + 5, y - 2, '#d6f2b0', 1); art.line(x + 4, y - 2, x + 8, y - 4, '#3f7a3a', 1.4)
}
const bridge = (E, w, h) => {
  const { art } = E
  art.rect(0, 0, w, h, '#5d5470'); art.rect(0, 0, w, h * .4, '#c98474'); art.rect(0, h * .3, w, h * .14, '#e6b48c')
  for (let y = h * .56, n = 0; y < h; y += 9, n++) { art.rect(0, y, w, 9, n % 2 ? '#8a6241' : '#96704c'); art.rect(0, y, w, 1, '#5a4030') }
  for (let x = 10; x < w; x += 34) { art.rect(x, h * .34, 5, h * .24, '#4a3428'); art.rect(x + 1, h * .34, 2, h * .24, '#8a6241') }
  art.rect(0, h * .37, w, 4, '#a5794f'); art.rect(0, h * .46, w, 3, '#8a6241')
  for (let n = 0; n < 6; n++) art.oval(n * 32, h * .55 + n % 2 * 8, 30, 5, '#f4f1ea38')
  leaf(E, 38, h - 14)
}
export default { eggs: { 'fog_evening.comb': (E, x, y) => leaf(E, x, y) }, eggPictures: { 'fog_evening.any': bridge } }
