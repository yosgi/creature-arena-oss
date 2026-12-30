// Wiring table for story music and sounds: which story moment changes the mood of the music, and
// which server message plays which sound. Only decisions live here (pure functions plus a little
// state across packets); the sounds are synthesised in audio.js.
// - STORY_TRIGGERS: each row matches real ids (spot ids of dialogues, story points, gyms and
//   bosses, region ids, chapter flags, weather, day and night) and gives a mood (MOODS in audio/scenes.js)
//   or music (a regional variant). The first match from the top wins: specific ids first, fallbacks
//   by spot kind last.
// - storyScene(): called by game.js once per field packet; adds story (the mood) to the scene. The
//   starter choice and the result screen with a badge are handled here too. This module only
//   reports what is wanted now; audio/story_director.js adds hysteresis, so dialogues
//   opening and closing do not flicker.
// - fightSting(): the opening sting when the field turns into a boss, gym or legend battle.
// - talkVoice() / fieldSfx(): speakers and walking to sounds.
//
// test_story_audio.py checks every id in the table against journey.SPOTS, regions and the chapter
// code, so a misspelt id fails.

// Coastal regions with the sound of waves (outdoor regions with coast=True in regions.py).
export const COAST_ZONES = ['rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay', 'fog_harbor']

// Fields of when:
//   scene    state.scene.kind ('field' | 'pick' | 'wildResult'); without it a row matches only in the field, rooms included
//   point    the open story point or dialogue (trip.point.id)
//   kind     spot kind of the current point (gym / boss / legend / elite / story ...)
//   region   id of the player's region (regions.REGION_IDS)
//   sky      weather; night: true only at night, false only by day
//   flag     [path in trip, value]; true means any truthy value
//   badge    the result includes a badge
//   button   the point has a button with this command ('fight': the step where the fight starts)
//   mine     the value at this path in trip equals the player's seat (escort.1: whom it follows)
//
// Choosing a mood: this is a warm game. When in doubt use warm, or no row, which keeps the region's
// music; mystery for following clues; playful for pranks and hide-and-seek; uncanny only when
// something is really wrong; sad for parting and loss; tense for villains, fire and the moments
// before a boss.
//
// Rows with zone: true are quest states that hold for a whole stretch, and each plays only for
// ZONE_MS. An empty mood explicitly keeps the region's music. chapter only groups rows for readers:
// 0 is home (Tide Town, Windmill Meadow, the ranch, Starfall Lake), 1-5 the chapters.
export const STORY_TRIGGERS = [
  // ---- Opening and starters ----
  { id: 'starter', chapter: 0, when: { scene: 'pick' }, mood: 'rival' }, // choosing a starter: the theme of two friends who promised to meet at the summit
  { id: 'badge', chapter: 0, when: { scene: 'wildResult', badge: true }, mood: 'celebrate' }, // a badge on the gym's result screen
  { id: 'opening', chapter: 0, when: { point: ['tide_opening'] }, mood: 'rival' }, // the morning of departure
  // ---- Home: Tide Town, the Ampharos waiting for its trainer ----
  { id: 'tide_reveal', chapter: 0, when: { point: ['tide_reveal'] }, mood: 'sad' }, // Haiyin: Ampharos' trainer never came back from the sea
  { id: 'lamplight_night', chapter: 0, when: { point: ['lamplight'], night: true }, mood: 'night' }, // sitting with Ampharos at night
  { id: 'lamplight', chapter: 0, when: { point: ['lamplight', 'old_photo'] }, mood: 'warm' }, // with Ampharos at the lighthouse, looking at the old photo of it and its trainer
  { id: 'tide_outcome', chapter: 0, when: { point: ['tide_outcome', 'dragon_photo', 'dragon_print', 'tide_letter', 'tide_letter_same'] }, mood: 'warm' }, // the talk after sharing the bread or not, and the photo that follows
  { id: 'tide_departure', chapter: 0, when: { point: ['tide_departure'] }, mood: 'heroic' }, // leaving Tide Town for Windmill Meadow
  // ---- Home: Windmill Meadow, the ranch, Starfall Lake ----
  { id: 'road_snorlax', chapter: 0, when: { point: ['road'] }, mood: 'playful' }, // a snoring Snorlax blocks the mountain road
  { id: 'road_flute', chapter: 0, when: { point: ['flute'] }, mood: 'warm' }, // the bamboo flute outside the mill
  { id: 'meadow_result', chapter: 0, when: { point: ['meadow_result'] }, mood: 'celebrate' }, // the road to the ranch is open
  // Ranch: meeting A-Xiang does not change the music, to avoid giving anything away. The note at
  // the bell is a mystery, and confronting him (the panel has a challenge button) is tense.
  { id: 'ranch_evidence', chapter: 0, when: { point: ['ranch_evidence'] }, mood: 'mystery' },
  { id: 'ranch_confront', chapter: 0, when: { point: ['ranch_fraud'], button: 'fight' }, mood: 'tense' },
  { id: 'ranch_offer', chapter: 0, when: { point: ['ranch_fraud'] }, mood: '' }, // empty mood: keep the region's music instead of the gym_staff fallback
  { id: 'ranch_return', chapter: 0, when: { point: ['ranch_return'] }, mood: 'warm' }, // the lamb comes home
  { id: 'lake_first', chapter: 0, when: { point: ['lake_first', 'suicune'] }, mood: 'legend' }, // Suicune walks on the lake, and the later battle in the middle of it
  { id: 'lake_aftermath', chapter: 0, when: { point: ['lake_aftermath'] }, mood: 'warm' }, // Ampharos came to help against Suicune and stays a while before returning to the lighthouse
  { id: 'lake_net', chapter: 0, when: { point: ['lake_net'] }, mood: 'tense' }, // the figure in black and Lapras caught in a net
  { id: 'lake_rescue', chapter: 0, when: { point: ['lake_rescue', 'lake_welcome'] }, mood: 'warm' }, // the net is cut and Lapras wants to come along
  // Misty Pines, "Count to ten": the first lines of dialogue. The zone rows at the end cover the
  // time inside the school.
  { id: 'school_stolen', chapter: 0, when: { point: ['school_stolen'] }, mood: 'mystery' }, // the journal is snatched away
  { id: 'school_ears', chapter: 0, when: { point: ['school_ears'] }, mood: 'playful' }, // your shadow has ears
  { id: 'school_home', chapter: 0, when: { point: ['school_home'] }, mood: 'warm' }, // found you, A-Ying
  { id: 'school_ghost', chapter: 0, when: { point: ['school', 'school_keeper'] }, mood: 'playful' }, // playing with A-Ying
  // Shipwreck Bay: tense while the village burns, warm again after the rain. The zone rows below
  // cover the time between dialogues.
  { id: 'bay_after', chapter: 0, when: { point: ['bay', 'bay_aunt', 'bay_man', 'bay_elder', 'bay_carp'], flag: ['bay.rained', true] }, mood: 'warm' },
  { id: 'bay_farewell', chapter: 0, when: { point: ['bay_rained', 'bay_parting', 'bay_farewell', 'bay_lamp', 'bay_homecoming'] }, mood: 'warm' },
  { id: 'bay_down', chapter: 0, when: { point: ['bay_down'] }, mood: 'sad' }, // it looks back and sees the burning village
  { id: 'bay_hold', chapter: 0, when: { point: ['hold_box', 'hold_bell'] }, mood: 'mystery' }, // those who hid in the hold
  { id: 'bay_fire', chapter: 0, when: { point: ['bay', 'bay_intro', 'bay_ask', 'bay_aunt', 'bay_man', 'bay_elder', 'bay_west', 'bay_mast', 'bay_east'] }, mood: 'tense' },
  // North Wind mountain, "The broken bridge": the minigames of the three households are in the zone
  // rows at the end.
  { id: 'north_snatch', chapter: 0, when: { point: ['north_bird'] }, mood: 'tense' }, // Skarmory has snatched the end of the rope
  { id: 'north_carve', chapter: 0, when: { point: ['north_carve', 'north_told'] }, mood: 'mystery' }, // the lighthouse carved into the old bridge post
  { id: 'north_match', chapter: 0, when: { point: ['bridge'], button: 'fight' }, mood: 'heroic' }, // a match with Machamp once the bridge is repaired
  { id: 'north_meet', chapter: 0, when: { point: ['north_meet'] }, mood: 'warm' }, // Machamp carrying beams alone, and stooped old Mubo
  { id: 'north_gift', chapter: 0, zone: true, when: { flag: ['north.gives', true] }, mood: 'warm' }, // the rest of the rope for the nest
  { id: 'north_ending', chapter: 0, when: { point: ['north_ending'] }, mood: 'warm' }, // hot soup in front of Tang's house
  { id: 'north_walk', chapter: 0, zone: true, when: { flag: ['north.step', 'walk'] }, mood: 'warm' }, // Mubo crosses the bridge by himself
  { id: 'north_play', chapter: 0, zone: true, when: { flag: ['north.play', true] }, mood: 'playful' }, // herding, playing with Larvitar, receiving the feather grass
  // Red Rock Valley, the village without shadows: its own warm tune (villageSound) all along; only
  // the well showing the wasteland turns uncanny.
  { id: 'valley_mirror', chapter: 0, when: { point: ['well'], flag: ['valley.mirror', true] }, mood: 'uncanny' },
  { id: 'valley_memory', chapter: 0, when: { point: ['valley_memory'] }, mood: 'sad' }, // Ninetales' memory
  { id: 'valley_dawn', chapter: 0, when: { point: ['valley_dawn'] }, mood: 'warm' }, // morning in the valley
  { id: 'valley_home', chapter: 0, when: { point: ['village', 'well', 'valley_enter', 'valley_granny', 'valley_alu', 'valley_kids', 'valley_gu', 'valley_guest', 'valley_note',
    'valley_grave', 'valley_graveside', 'valley_farewell', 'valley_stay', 'valley_send', 'valley_track',
    'valley_door0', 'valley_door1', 'valley_door2', 'valley_door3', 'valley_door4', 'valley_door5'] }, mood: '' }, // keep the village's music explicitly
  // ---- Chapter 2: the ones left behind ----
  { id: 'ch2_waiting', chapter: 2, when: { point: ['ahe_mother', 'letter_pile'] }, mood: 'sad' }, // the station cat waiting for a train, and A-He's last letter
  { id: 'ch2_morning', chapter: 2, when: { point: ['chestnut_morning'] }, mood: 'warm' }, // Chestnut follows in the morning
  { id: 'ch2_hound', chapter: 2, when: { point: ['hound'] }, mood: 'tense' }, // the hound before the last train
  // ---- Chapter 3: we begin to differ ----
  { id: 'ch3_reluctant', chapter: 3, when: { point: ['reluctant'] }, mood: 'sad' }, // the clay soldier who does not want to compete
  { id: 'ch3_heart', chapter: 3, when: { point: ['heart_talk'] }, mood: 'warm' }, // two folding stools under the old tree: a talk from the heart
  { id: 'ch3_rival', chapter: 3, when: { point: ['rival2'] }, mood: 'rival' }, // second rival battle, on the root bridge
  { id: 'ch3_glyphs', chapter: 3, when: { point: ['buoy', 'glyph0', 'glyph1', 'glyph2'] }, mood: 'mystery' }, // the half-buried buoy and the inscriptions of the stone circle
  { id: 'ch3_stele', chapter: 3, when: { point: ['stele'] }, mood: 'legend' }, // the sleeping king of the steles
  // ---- Chapter 4: the city without trainers ----
  { id: 'ch4_chase_marks', chapter: 4, when: { point: ['chase_a0', 'chase_a1', 'chase_b0', 'chase_b1'] }, mood: 'playful' }, // familiar small footprints: the starter ran off to play with those from the hall
  { id: 'ch4_roster', chapter: 4, when: { point: ['roster'] }, mood: 'sad' }, // the list of creatures that no longer know their trainers
  { id: 'ch4_fog', chapter: 4, when: { point: ['gear0', 'gear1'] }, mood: 'mystery' }, // the old gears of the clock tower
  { id: 'ch4_elders', chapter: 4, when: { point: ['hall_keeper', 'ashore'] }, mood: 'warm' }, // Granny Qi and the old shipwright A-An
  { id: 'ch4_faceless', chapter: 4, when: { point: ['faceless0', 'faceless1', 'faceless2'] }, mood: 'uncanny' }, // the small figure in the fog (the faceless one)
  // the woods outside the city, "Whose home is the fog"
  { id: 'fog_enter', chapter: 4, when: { point: ['fog_enter'] }, mood: 'uncanny' }, // separated while crossing the bridge
  { id: 'fog_thin', chapter: 4, when: { point: ['fog_thin'] }, mood: 'warm' }, // the fog thins and the two see each other again
  { id: 'fog_choice', chapter: 4, when: { point: ['fog_bridge', 'fog_lead'], button: 'straight' }, mood: 'tense' }, // the argument at the bridge
  { id: 'fog_challenge', chapter: 4, when: { point: ['fog_lead'], button: 'fight' }, mood: 'tense' }, // Weezing blocks the way
  { id: 'fog_track', chapter: 4, when: { point: ['fog_print0', 'fog_print1', 'fog_ditch', 'fog_hollow'] }, mood: 'mystery' }, // following the tracks of the Hazefox
  { id: 'fog_found', chapter: 4, when: { point: ['fog_groom'] }, mood: 'warm' }, // kneeling down to brush it
  { id: 'fog_home', chapter: 4, when: { point: ['fog_lead', 'fog_granny', 'fog_aside', 'fog_bridge', 'fog_fade', 'fog_ending'] }, mood: 'sad' }, // the two meetings, the farewell and the endings
  { id: 'ch4_swarm', chapter: 4, when: { point: ['fog_swarm', 'wujian'] }, mood: 'heroic' }, // the starter steps forward by itself; gym leader Wujian
  // ---- Chapter 5: separate ways ----
  { id: 'ch5_lab_incident', chapter: 5, when: { flag: ['chapter5.incident', true], region: ['lab_yard', 'room.lab_main', 'room.lab_archive'] }, music: { family: 'cave', variant: 'bare' } }, // sparse music around the lab after the incident at the base
  { id: 'ch5_gorge_storm', chapter: 5, when: { region: ['thunder_gorge'], sky: '雷雨' }, music: { family: 'mountain', variant: 'thunderstorm' } }, // i18n: skip, a thunderstorm in Thunder Canyon
  { id: 'ch5_camp', chapter: 5, when: { point: ['xm_camp'] }, mood: 'rival' }, // the homing society's canyon camp
  { id: 'ch5_a_line', chapter: 5, when: { point: ['a_nest', 'a_ring', 'a_tag'] }, mood: 'mystery' }, // route A: nest on the ledge, old paper, cage tag
  { id: 'ch5_b_line', chapter: 5, when: { point: ['b_seal', 'b_memo', 'b_log', 'fusebox'] }, mood: 'tense' }, // route B: seals, drawer, filing cabinet, main switch
  { id: 'ch5_rival', chapter: 5, when: { point: ['rival3'] }, mood: 'rival' }, // third rival battle, on the chain bridge
  { id: 'ch5_lan', chapter: 5, when: { point: ['lan'] }, mood: 'heroic' }, // gym leader Lan
  // ---- Fallbacks by kind ----
  { id: 'kind_gym', chapter: 0, when: { kind: ['gym'] }, mood: 'heroic' }, // gym panel: before the big match
  { id: 'kind_legend', chapter: 0, when: { kind: ['legend'] }, mood: 'legend' }, // legendary creatures
  { id: 'kind_boss', chapter: 0, when: { kind: ['boss', 'gym_staff'] }, mood: 'tense' }, // bosses and opponents who block the way
  { id: 'kind_elite', chapter: 0, when: { kind: ['elite'] }, mood: 'mystery' }, // following hidden tracks
  // ---- Uncanny places: play as long as the condition holds (not zone rows) and return to the
  // region's music
  // afterwards. Story points and fallbacks by kind take precedence. Keep these rare: the rarer, the
  // more they frighten. ----
  { id: 'pines_night', chapter: 0, when: { region: ['mist_pines'], night: true, flag: ['school.mood', 'eerie'] }, mood: 'mystery' }, // Misty Pines at night until Shade is found: curious, on tiptoe; the uncanny one is for the school itself
  { id: 'fog_apart', chapter: 4, when: { region: ['fog_woods'], flag: ['fog', 2] }, mood: 'uncanny' }, // the woods outside the city while the two are separated (fog_story.fog_level)
  // ---- Quest states (zone): conditions that hold for a whole quest. Last, so that story points
  // and fallbacks
  // win. They play for ZONE_MS (about 90 s) after entering a region or finishing a story point,
  // then the region's music returns, so no tune loops for ten minutes. ----
  { id: 'ch4_chase', chapter: 4, zone: true, when: { flag: ['chapter4.hold', 'chasing'] }, mood: 'playful' }, // the starter that ran into the foggy woods (per player)
  { id: 'school_eerie', chapter: 0, zone: true, when: { flag: ['school.mood', 'eerie'] }, mood: 'uncanny' }, // someone in the fog counts to nine: before the first find
  { id: 'school_play', chapter: 0, zone: true, when: { flag: ['school.mood', 'play'] }, mood: 'playful' }, // hide-and-seek becomes fun
  { id: 'school_warm', chapter: 0, zone: true, when: { flag: ['school.mood', 'warm'] }, mood: 'warm' }, // around the count to ten
  { id: 'bay_burning', chapter: 0, zone: true, when: { flag: ['bay.phase', 'burn'] }, mood: 'tense' },
  { id: 'bay_raging', chapter: 0, zone: true, when: { flag: ['bay.phase', 'ready'] }, mood: 'tense' },
  { id: 'bay_rain', chapter: 0, zone: true, when: { flag: ['bay.phase', 'rain'] }, mood: 'warm' },
]

// Opening stings of bosses and gyms: spot id to chapter, which sets key and motif. Legends use
// legendIntro.
export const BOSS_STINGS = {
  tide: 0, wind: 0, tide_rematch: 0, wind_rematch: 0, road: 0, bay: 0, school: 0, bridge: 0, north_bird: 0, village: 0, ranch_fraud: 0, lake_net: 0,
  maple: 1,
  tower_owl: 2, switchyard: 2, hound: 2,
  sandstone: 3, deepwood: 3, stele: 3,
  fog_gym: 4, clocktower: 4, fog_swarm: 4, fog_lead: 4,
  canyon_gym: 5, no07: 5,
}
export const LEGEND_STINGS = ['lake_first', 'suicune', 'raikou', 'entei', 'mew', 'ho-oh', 'elderheart', 'thundrel']

// Reads a path in trip, such as 'chapter4.hold' or 'escort.0'.
function dig(obj, path) {
  let v = obj
  for (const k of path.split('.')) { if (v == null) return undefined; v = v[k] }
  return v
}

// Whether a row matches. ctx: { scene, point, kind, region, sky, night, trip, badge }
export function matches(when, ctx) {
  const scene = ctx.scene || 'field'
  if ((when.scene || 'field') !== scene) return false
  if (when.point && !when.point.includes(ctx.point)) return false
  if (when.kind && !when.kind.includes(ctx.kind)) return false
  if (when.region && !when.region.includes(ctx.region)) return false
  if (when.sky && when.sky !== ctx.sky) return false
  if (when.night != null && when.night !== !!ctx.night) return false
  if (when.badge && !ctx.badge) return false
  if (when.button && !(ctx.buttons || []).includes(when.button)) return false
  if (when.mine && dig(ctx.trip || {}, when.mine) !== ctx.me) return false
  if (when.flag) {
    const v = dig(ctx.trip || {}, when.flag[0])
    if (when.flag[1] === true ? !v : v !== when.flag[1]) return false
  }
  return true
}

// Mood music: { mood, id, zone } of the first matching row, or null.
export function resolveStory(ctx) {
  for (const row of STORY_TRIGGERS) {
    if (!('mood' in row) || !matches(row.when, ctx)) continue
    return row.mood ? { mood: row.mood, id: row.id, zone: !!row.zone } : null
  }
  return null
}
// A day on which something sad has happened (state.quiet, Bond.quiet_day): whatever would ring out cheerfully is
// one soft, short sound instead, and the end of a story step has none. evolveRise only gets softer.
const SOFT = ['back', { volume: .4, pitch: -7 }]
export const QUIET_CUES = {
  victory: SOFT, knockDown: SOFT, caught: SOFT, levelUp: SOFT, evolve: SOFT, evolveFanfare: SOFT, badge: SOFT, itemGet: SOFT, keyItem: SOFT,
  questAccept: SOFT, fishSplash: ['splash', { volume: .4 }], heal: ['heal', { volume: .4 }], evolveRise: ['evolveRise', { volume: .4 }],
  // A good press in a battle. The ticks before it stay as they are: they help to press in time.
  timingGood: ['timingGood', { volume: .4, pitch: 0 }], timingPerfect: ['timingPerfect', { volume: .4, pitch: 0 }],
  timingBoth: ['timingBoth', { volume: .4, pitch: 0 }],
  questComplete: null,
}
// Whether this frame of the arena ends its music for today: with 'battle_ended' it would play the tune of a victory.
export const endsQuietly = (frame, quiet) => !!quiet && !!frame?.events?.some(e => e?.type === 'battle_ended')
// [cue, opts] as it sounds today, or null for silence.
export function cueToday(cue, opts, quiet) {
  if (!quiet || !Object.hasOwn(QUIET_CUES, cue)) return [cue, opts]
  const soft = QUIET_CUES[cue]
  return soft && [soft[0], { ...opts, ...soft[1] }]
}
// How long a quest state's mood plays each time (ms) before the region's music returns; a new
// region or the next story point starts it again.
export const ZONE_MS = 90000

// Regional variants: a matching music row changes the variant, otherwise music is returned as it
// is.
export function variantFor(music, ctx) {
  for (const row of STORY_TRIGGERS) if (row.music && matches(row.when, ctx)) return { ...row.music }
  return music
}

// The old village in Red Rock Valley has its own sound: { music, beds }, or null outside it and
// after the story. Voices and spoons fall silent step by step until only wind is left; the tune
// slows down at the choice and stops when the village vanishes.
const HEARTH = variant => ({ family: 'town', variant })
export function villageSound(v) {
  if (!v || !v.near && v.sound !== 'fade') return null
  switch (v.sound) {
    case 'warm': return { music: HEARTH('hearth'), beds: v.phase === 'odd' ? ['kitchen', 'wind'] : ['chatter', 'kitchen'] }
    case 'slow': return { music: HEARTH('hearthSlow'), beds: ['wind'] }
    case 'fade': return { music: HEARTH('hush'), beds: v.fade > 20 ? ['wind', 'birds'] : ['wind'] }
    default: return { beds: ['wind', 'birds'] }
  }
}

// Maple Bridge: the next phrase is played by the instrument of the current quarter (VOICES in
// audio.js). Sprout Bio's building has a tune of its own.
export function townSound(id, pos) {
  if (id?.startsWith('room.sprout_')) return { music: { family: 'town', variant: 'sprout' }, beds: [] }
  if (id !== 'maple_bridge' || !pos) return null
  const x = pos[0] / 24, y = pos[1] / 24
  return { voice: y >= 33 ? 'park' : x < 26 ? 'market' : x >= 44 ? 'modern' : '' }
}

const isNight = minutes => Math.abs((minutes ?? 720) / 60 - 12) > 5

// Remembers the last story point and region seen in the field, to recognise a battle just entered
// from a panel.
const memo = { spots: null, point: null, at: 0, fight: '', zone: '', zoneSince: 0 }
const clock = () => (globalThis.performance ? performance.now() : Date.now())

/* storyScene(scene, state, me, regionIds) returns the scene with story / coast added, or unchanged.
   scene is the result of fieldScene() in game/sound.js and may be null; the starter choice has none and
   gets the friends' theme here. */
export function storyScene(scene, state, me, regionIds = [], now = clock()) {
  const kind = state?.scene?.kind
  if (kind === 'pick') {
    const hit = resolveStory({ scene: 'pick' })
    return hit ? { mode: 'title', story: hit.mood, storyId: hit.id } : scene
  }
  if (!scene) return scene
  if (kind === 'wildResult') {
    if (state.quiet) return null // no tune under the result on such a day
    const hit = resolveStory({ scene: 'wildResult', badge: !!state.scene.badge })
    return hit ? { ...scene, story: hit.mood, storyId: hit.id } : scene
  }
  if (kind !== 'field') return scene
  memo.fight = '' // back in the field: the next battle may have a sting again
  const s = state.scene, trip = s.trip
  const region = state.players?.[me]?.region
  const regionId = regionIds[region]
  const point = trip?.point
  const spot = point && trip.spots?.find(x => x.id === point.id)
  if (trip && point) { memo.spots = trip.spots || null; memo.point = point.id; memo.at = now }
  const buttons = point?.buttons?.map(b => b[0])
  const ctx = { scene: 'field', point: point?.id, kind: spot?.kind, region: regionId, sky: trip?.sky, night: isNight(s.minutes), trip, me, buttons }
  let hit = resolveStory(ctx)
  if (state.quiet && ['celebrate', 'playful'].includes(hit?.mood)) hit = null
  if (point) memo.zone = '' // a dialogue or panel counts as a new story point, after which quest states play again
  if (hit?.zone) {
    const key = hit.id + '|' + regionId
    if (memo.zone !== key) { memo.zone = key; memo.zoneSince = now }
    else if (now - memo.zoneSince > ZONE_MS) hit = null
  } else if (!point) memo.zone = ''
  const out = { ...scene }
  if (COAST_ZONES.includes(regionId)) out.coast = true
  // Houses in Shipwreck Bay are still burning: add the sound of fire.
  if (trip?.bay?.houses?.some(h => h === 'burning' || h === 'collapsed' || h === 'charred') && !(trip.bay.scene?.kind === 'rain' && trip.sky === '阵雨')) out.burning = true
  // The bridge on North Wind mountain is repaired: less wind.
  if (['soup', 'done'].includes(trip?.north?.step)) out.calm = true
  if (hit) { out.story = hit.mood; out.storyId = hit.id }
  return out
}

/* fightSting(state, now) returns { cue, chapter, kind } or null. Called with the packet that enters
   a battle. Only when a story point was seen in the field within the last 10 s and the battle's
   trial is a boss, gym or legend spot of that region, and only once per battle, so
   reconnecting does not repeat it. */
export function fightSting(state, now = clock()) {
  const s = state?.scene
  if (!s || s.kind !== 'wildFight') { memo.fight = ''; return null }
  const key = (s.site || s.trial || '') + '|' + (s.key || '')
  if (memo.fight === key) return null
  memo.fight = key
  if (!s.trial || !memo.spots || now - memo.at > 10000) return null
  const spot = memo.spots.find(x => x.id === s.site) || memo.spots.find(x => x.id === memo.point && x.form === s.key)
  if (!spot) return null
  if (LEGEND_STINGS.includes(spot.id)) return { cue: 'legendIntro', chapter: 0, kind: 'legend' }
  if (Object.hasOwn(BOSS_STINGS, spot.id)) return { cue: 'bossIntro', chapter: BOSS_STINGS[spot.id], kind: spot.kind === 'gym' ? 'gym' : 'boss' }
  return null
}
export function _resetMemo() { memo.spots = null; memo.point = null; memo.at = 0; memo.fight = ''; memo.zone = ''; memo.zoneSince = 0 }

// The blip per line of dialogue has three voices: narrator (soft), creature (chirping glide),
// person (square wave). names are creature names (values of map.names / map.forms); speaking
// creatures of the story are listed too, for the time before the index has loaded.
const CREATURE_SPEAKERS = ['电龙', '水君', '拉普拉斯', '卡比兽', '栗子', '咩利羊', '小卷', '阿影', '九尾'] // i18n: skip
export function talkVoice(speaker, names) {
  if (!speaker || speaker === '旁白') return 'narrator'
  if (CREATURE_SPEAKERS.includes(speaker)) return 'creature'
  if (names) for (const k in names) if (names[k] === speaker) return 'creature'
  return 'person'
}

// Walking sounds: steps by surface, and bumping (a direction is held without moving). State is kept
// in the module and updated once per packet without allocating. Map characters: '=' paved road, '+'
// wooden bridge; others follow the region's look (beach, snow, rock) or are grass; rooms have
// wooden floors.
const steps = { x: 0, y: 0, t: -1e9, moving: false, stuckSince: -1, bumpAt: -1e9, region: -1 }
// look is the region's look (regions.LOOKS): beaches (detail shells), snow and bare soil use a
// gritty step.
export function surfaceFor(ch, indoor, look) {
  if (indoor) return 'wood'
  if (ch === '+') return 'bridge'
  if (ch === '=') return 'stone'
  if (ch === ',' || look && (look.detail === 'shells' || look.detail === 'snow' || look.soil)) return 'sand'
  return 'grass'
}
// Quest finished: trip.story has one more solved step (bay / school / ... in journey.STEPS), or a
// story spot of the same region became done. After connecting or changing region only the baseline
// is recorded.
const quests = { steps: -1, done: new Set(), region: -1, seen: null }
export function questSfx(trip, region, beep) {
  if (!trip) return ''
  // The end of Red Rock Valley is not a "quest complete": that moment belongs to the wind.
  const n = trip.story ? Object.keys(trip.story).filter(k => k !== 'village').length : 0
  let fire = quests.steps >= 0 && n > quests.steps
  quests.steps = n
  const fresh = region !== quests.region
  quests.region = region
  for (const s of trip.spots || []) {
    if (s.kind !== 'story' || s.quiet) continue
    if (s.done) {
      if (!fresh && !quests.done.has(s.id) && quests.seen?.has(s.id)) fire = true
      quests.done.add(s.id)
    } else quests.done.delete(s.id)
  }
  quests.seen = new Set((trip.spots || []).map(s => s.id))
  if (fire) { beep('questComplete'); return 'questComplete' }
  return ''
}
export function _resetSfx() { quests.steps = -1; quests.done.clear(); quests.region = -1; quests.seen = null; steps.region = -1; steps.t = -1e9; steps.bumpAt = -1e9 }

/* fieldSfx(p, a, rows, tile, indoor, beep, look, now) returns the sound it played ('step' / 'bump'
   / 'questComplete' / '') for tests. p: this player (pos, moving, sneak, region); a: state.scene;
   rows: the map; beep: beep(cue, sec, delay, opts) from field.js. */
export function fieldSfx(p, a, rows, tile, indoor, beep, look, now = clock()) {
  if (!p || !p.pos) return ''
  const quest = questSfx(a?.trip, p.region, beep)
  const [x, y] = p.pos
  if (p.region !== steps.region) { steps.region = p.region; steps.x = x; steps.y = y; steps.stuckSince = -1; return '' }
  const moved = Math.hypot(x - steps.x, y - steps.y)
  let out = ''
  if (p.moving && moved < 0.5) {
    // A direction is held but the position does not change: a bump, once it lasts 250 ms and then
    // at most every 0.7 s.
    if (steps.stuckSince < 0) steps.stuckSince = now
    else if (now - steps.stuckSince > 250 && now - steps.bumpAt > 700) { steps.bumpAt = now; out = 'bump'; beep('bump') }
  } else steps.stuckSince = -1
  if (p.moving && moved >= 0.5 && !p.sneak && now - steps.t > 300 && moved < 200) {
    const ch = rows?.[Math.floor(y / tile)]?.[Math.floor(x / tile)]
    steps.t = now
    out = 'step'
    beep('step', 0, 0, { surface: surfaceFor(ch, indoor, look), volume: 0.7 })
  }
  steps.x = x; steps.y = y
  return out || quest
}
