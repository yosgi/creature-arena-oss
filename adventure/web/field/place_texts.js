// Texts that belong to a place: a message shown there is gone in the next room or on the next map, and
// is never shown a second time after the change.
export function placeTexts() {
  let place = null, last = null
  return {
    // Whether the player has just come from another place, so that its texts have to go.
    enter(z) { const left = place !== null && place !== z; place = z; return left },
    // Whether this message [time, text, ...] of the server is a new one.
    fresh(message) { if (!message || message[0] === last) return false; last = message[0]; return true },
    forget() { place = last = null },
  }
}
