// How long an hour of the game lasts, in real seconds: the same as server/world/day.py, compared by
// tests/test_ranch_flock.py. Whatever moves by the clock of the game takes its pace from here.
export const HOUR = 60
// Real seconds as minutes of the game.
export const inMinutes = seconds => seconds * 60 / HOUR
