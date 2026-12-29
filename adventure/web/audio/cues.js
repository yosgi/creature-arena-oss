// The named effects with their rate limits, priorities and how much they lower the music. How they
// sound is in recipes.js.

export const MAX_SFX = 12 // most effect groups at once
export const CUES = ['ui', 'confirm', 'back', 'menuOpen', 'menuClose', 'step', 'talk', 'throw', 'wobble',
  'caught', 'escaped', 'knockDown', 'getUp', 'card', 'signature', 'hit', 'victory', 'loss', 'levelUp', 'timingLead', 'timingPress',
  'timingGood', 'timingPerfect', 'timingBoth', 'evolve', 'evolveRise', 'evolveFanfare', 'coin', 'fishBite', 'fishNibble', 'fishSplash', 'reel', 'door', 'rustle', 'notice', 'error',
  // story and everyday life
  'itemGet', 'keyItem', 'questAccept', 'questComplete', 'badge', 'heal', 'shopBell', 'purchase', 'save',
  'jump', 'bump', 'splash', 'treeShake', 'rockSearch', 'encounter', 'pageTurn', 'bossIntro', 'legendIntro', 'episode',
  // Shipwreck Bay (bay.js)
  'beamCharge', 'beamFire', 'houseFall', 'dragonRoar', 'dragonPurr', 'ropeCut', 'cagePry', 'stoneShift',
  // riding (mounts.js)
  'mountUp', 'swim', 'mountHum', 'surge', 'hoof', 'neigh', 'whistle',
  // the two trainers together (bond.js) and the camera (photo.js)
  'clap', 'shutter']
// Everything from itemGet on, for tests and the demo page.
export const NEW_CUES = CUES.slice(CUES.indexOf('itemGet'))

// Shortest interval between repeats of a sound (ms); 30 for the others.
export const RATE = { step: 120, ui: 40, talk: 55, wobble: 180, hit: 45, reel: 70, coin: 45, rustle: 90, notice: 150, error: 120,
  itemGet: 300, keyItem: 800, questAccept: 1000, questComplete: 1500, badge: 3000, heal: 2000, shopBell: 400, purchase: 120,
  save: 60000, jump: 150, bump: 600, splash: 200, treeShake: 300, rockSearch: 300, encounter: 800, pageTurn: 80,
  bossIntro: 3000, legendIntro: 3000, episode: 1500,
  beamCharge: 1000, beamFire: 700, houseFall: 600, dragonRoar: 2000, dragonPurr: 900, ropeCut: 150, cagePry: 150, stoneShift: 150,
  mountUp: 300, swim: 260, mountHum: 1500, surge: 1500, hoof: 45, neigh: 900, whistle: 500,
  clap: 200, shutter: 300 }
// Large sounds duck the music by themselves [amount, seconds].
export const AUTO_DUCK = { signature: [0.55, 1.4], victory: [0.7, 2.6], loss: [0.7, 2.6], evolve: [0.7, 3.2], evolveRise: [0.6, 3.6], evolveFanfare: [0.8, 3.0],
  caught: [0.5, 1.6], levelUp: [0.45, 1.2], knockDown: [0.35, 1.0],
  itemGet: [0.4, 1.0], keyItem: [0.6, 1.8], questAccept: [0.45, 1.2], questComplete: [0.6, 2.0], badge: [0.8, 3.2],
  heal: [0.6, 2.2], encounter: [0.3, 0.6], bossIntro: [0.85, 2.4], legendIntro: [0.8, 3.0],
  dragonRoar: [0.6, 2.4], houseFall: [0.35, 1.0] }
// Priority for voice stealing: higher is stolen later.
export const PRIORITY = { step: 0, ui: 0, talk: 0, rustle: 1, reel: 1, hit: 1, coin: 1, wobble: 2, card: 2,
  victory: 4, loss: 4, evolve: 4, evolveRise: 4, evolveFanfare: 4, caught: 4, signature: 3, levelUp: 3,
  bump: 0, pageTurn: 0, save: 1, splash: 1, treeShake: 1, rockSearch: 1, jump: 1, shopBell: 2, purchase: 2, itemGet: 3, encounter: 3,
  questAccept: 3, keyItem: 4, questComplete: 4, badge: 4, heal: 4, bossIntro: 4, legendIntro: 4, episode: 2,
  beamCharge: 2, beamFire: 3, houseFall: 3, dragonRoar: 4, dragonPurr: 2, ropeCut: 2, cagePry: 2, stoneShift: 2,
  mountUp: 1, swim: 0, mountHum: 2, surge: 2, hoof: 0, neigh: 2, whistle: 1,
  clap: 2, shutter: 2 }
export const _tables = { RATE, AUTO_DUCK, PRIORITY, MAX_SFX }
