// Things of the ranch's easter eggs (stories/ranch_eggs.py): the count that Damai and a partner
// share, as the same thought he has when he counts alone.
import { thought } from '../ranch_people.js'
const count = ({ art, c }, x, y, state) => thought(art, c, x + 1, y - 6, +state, false)
export default { 'count_sheep.count': count, 'count_sheep_home.count': count }
