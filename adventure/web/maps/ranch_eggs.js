// Things of the ranch's easter eggs (stories/ranch_eggs.py): the count that Damai and a partner
// share, as the same thought he has when he counts alone.
// This file also runs in terrain_worker.js, so it must not import ranch_people.js, which waits for the
// translations: a worker that waits while it loads loses what it was asked, and every map then stays
// dark for seconds. ranch_people.js puts its drawing here instead.
export const page = { thought: null }
const count = ({ art, c }, x, y, state) => page.thought?.(art, c, x + 1, y - 6, +state, false)
// The letter goes from hand to beak: ranch_bird.js draws it with the two who hold it.
export default { 'count_sheep.count': count, 'count_sheep_home.count': count, 'letter_bird.letter': () => {} }
