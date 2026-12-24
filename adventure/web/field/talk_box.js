// Where the box of the dialogue of this page lies, for the camera (lift in world/free_room.js).
import { $ } from './context.js'
import { boxPlace } from '../world/box_place.js'

export const talkBox = boxPlace(() => {
  if (document.body.dataset.talk === 'shared') return null // couch.js shows one for both
  const story = $('storyDialogue'), sheet = $('fieldSheet')
  return story && !story.hidden ? story : sheet?.open && sheet.querySelector('.storyDialogue') ? sheet : null
})
