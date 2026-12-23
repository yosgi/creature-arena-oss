// Switches between synthesised music and the mp3 tracks.

// Music player. music is what should play now: { scene, rest } for synthesised music (rest lowers
// it), { track, volume, cut } for an mp3 (cut stops the synthesised music at once), or neither to
// stop (reset loads the mp3 from the start next time). The rules are in music() in game/sound.js. In
// couch host mode 1P's page computes it and the host (couch.js) plays it; otherwise this page does.
export function musicPlayer(audio, song = new Audio()) {
  let track = ''
  return m => {
    if (!m.scene && !m.track) {
      song.pause()
      if (m.reset) track = ''
      audio.music(null)
      return
    }
    if (m.scene) {
      song.pause()
      track = ''
      audio.music(m.scene)
      if (m.rest) audio.duck(0.8, 1)
      return
    }
    audio.music(null, !!m.cut)
    if (m.track !== track) {
      song.src = './' + m.track + '.mp3'
      song.loop = true
      track = m.track
    }
    song.volume = m.volume
    if (song.paused) song.play().catch(() => {})
  }
}
