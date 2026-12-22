// 剧情配乐与剧情音效的「接线表」：哪些剧情时刻换哪种情绪配乐、哪些服务端消息放哪种音效。
// 这里只做判断（纯函数 + 一点点跨包状态），声音本身都在 audio.js 里合成。
//  - STORY_TRIGGERS：声明式表。每行用真实存在的 ID 匹配（对话 / 剧情点 / 道馆 / 首领的 spot ID、区域 ID、
//    章节标记、天气、昼夜），给出 mood（情绪配乐，audio.js 的 MOODS）或 music（换区域变体，原 chapterMusic）。
//    从上往下第一行命中的生效；具体 ID 在前，按 spot 种类的兜底在后。
//  - storyScene()：game.js 每个野外包调一次，在原来的场景上加 story（情绪），选初始伙伴和拿徽章的结算也在这里。
//    防闪烁（对话框开开关关）由 audio.js 的 createStoryDirector 做滞回，这里只报「现在想要什么」。
//  - fightSting()：从野外进入首领 / 道馆 / 传说战时，返回一段开场短音（bossIntro / legendIntro）。
//  - noticeCue() / talkVoice() / fieldSfx()：把服务端的提示文字、说话人、走路状态映射到音效。
// 测试：test_story_audio.py 会把这张表和 journey.SPOTS / regions / 章节代码逐项核对，ID 写错会直接失败。

// 有海浪声的海边区域（regions.py 里 coast=True 的野外）。
export const COAST_ZONES = ['rocky_shore', 'tide_town', 'white_sand', 'shipwreck_bay', 'fog_harbor']

// when 的字段：
//   scene   state.scene.kind（'field' | 'pick' | 'wildResult'）；没写时默认只在野外（含室内）匹配
//   point   当前打开的剧情点 / 对话（trip.point.id）
//   kind    当前剧情点的 spot 种类（gym / boss / legend / elite / story …）
//   region  玩家所在区域 ID（regions.REGION_IDS）
//   sky     天气；night 昼夜（true 只在夜里，false 只在白天）
//   flag    [trip 里的路径, 值]；值写 true 表示「为真即可」
//   badge   结算里拿到了徽章
//   button  当前剧情点的按钮里有这个命令（比如 'fight'：到了要动手的那一步）
//   mine    trip 里这个路径的值等于自己的座位号（比如第一章 escort 的第二项：小枫跟着谁）
// 选情绪：这是个暖心的游戏，拿不准就用 warm，或者不写这一行（保持区域音乐）；查线索用 mystery；
// 恶作剧、捉迷藏用 playful；真的不对劲才用 uncanny；离别和失去用 sad；反派、火场、首领之前用 tense。
// zone: true 的行是任务状态（整段任务都成立），每次只放 ZONE_MS；mood 为空串表示明确保持区域音乐。
// chapter 只是给人看的分组：0 = 家乡（潮汐镇、风车草原、牧场、星落湖），1–5 = 第一至第五章。
export const STORY_TRIGGERS = [
  // ---- 开场与初始伙伴 ----
  { id: 'starter', chapter: 0, when: { scene: 'pick' }, mood: 'rival' }, // 选初始伙伴：两人约好在顶峰见的伙伴主题
  { id: 'badge', chapter: 0, when: { scene: 'wildResult', badge: true }, mood: 'celebrate' }, // 道馆结算拿到徽章
  { id: 'opening', chapter: 0, when: { point: ['tide_opening'] }, mood: 'rival' }, // 出发的早晨
  // ---- 家乡：潮汐镇《等待归来的电龙》 ----
  { id: 'tide_reveal', chapter: 0, when: { point: ['tide_reveal'] }, mood: 'sad' }, // 海音：电龙的训练家出海未归
  { id: 'lamplight_night', chapter: 0, when: { point: ['lamplight'], night: true }, mood: 'night' }, // 夜里陪电龙坐一会儿
  { id: 'lamplight', chapter: 0, when: { point: ['lamplight', 'old_photo'] }, mood: 'warm' }, // 灯塔下陪着望海的电龙，看它和主人的旧照
  { id: 'tide_outcome', chapter: 0, when: { point: ['tide_outcome', 'dragon_photo', 'dragon_print'] }, mood: 'warm' }, // 送不送面包之后两人的交流，和接着拍的合照
  { id: 'tide_departure', chapter: 0, when: { point: ['tide_departure'] }, mood: 'heroic' }, // 离开潮汐镇，向风车草原出发
  // ---- 家乡：风车草原 / 牧场 / 星落湖 ----
  { id: 'road_snorlax', chapter: 0, when: { point: ['road'] }, mood: 'playful' }, // 山路上打呼噜挡路的卡比兽
  { id: 'road_flute', chapter: 0, when: { point: ['flute'] }, mood: 'warm' }, // 磨坊外的竹笛
  { id: 'meadow_result', chapter: 0, when: { point: ['meadow_result'] }, mood: 'celebrate' }, // 通往牧场的路开了
  // 牧场：第一次见阿响不换音乐（不提前暗示）；查到羊铃的纸条才是悬疑，回去对质（面板上有挑战按钮）是紧张。
  { id: 'ranch_evidence', chapter: 0, when: { point: ['ranch_evidence'] }, mood: 'mystery' },
  { id: 'ranch_confront', chapter: 0, when: { point: ['ranch_fraud'], button: 'fight' }, mood: 'tense' },
  { id: 'ranch_offer', chapter: 0, when: { point: ['ranch_fraud'] }, mood: '' }, // mood 为空：明确保持区域音乐（不落到 gym_staff 的兜底）
  { id: 'ranch_return', chapter: 0, when: { point: ['ranch_return'] }, mood: 'warm' }, // 小羊回家
  { id: 'lake_first', chapter: 0, when: { point: ['lake_first', 'suicune'] }, mood: 'legend' }, // 水君踏着湖面出现 / 湖心再战
  { id: 'lake_aftermath', chapter: 0, when: { point: ['lake_aftermath'] }, mood: 'warm' }, // 电龙赶来一起击退了水君，陪了一会儿才回灯塔
  { id: 'lake_net', chapter: 0, when: { point: ['lake_net'] }, mood: 'tense' }, // 黑衣人和被网缠住的拉普拉斯
  { id: 'lake_rescue', chapter: 0, when: { point: ['lake_rescue', 'lake_welcome'] }, mood: 'warm' }, // 解开渔网，拉普拉斯愿意同行
  // 雾松林《数到十》：对话前几行，校舍里的整段气氛在表末的 zone 行。
  { id: 'school_stolen', chapter: 0, when: { point: ['school_stolen'] }, mood: 'mystery' }, // 手记被叼走
  { id: 'school_ears', chapter: 0, when: { point: ['school_ears'] }, mood: 'playful' }, // 你的影子有耳朵
  { id: 'school_home', chapter: 0, when: { point: ['school_home'] }, mood: 'warm' }, // 找到你了，阿影
  { id: 'school_ghost', chapter: 0, when: { point: ['school', 'school_keeper'] }, mood: 'playful' }, // 陪阿影玩
  // 沉船湾：村子烧着的时候紧张，雨落下来以后暖回来（下面的 zone 行管没在说话的时候）。
  { id: 'bay_after', chapter: 0, when: { point: ['bay', 'bay_aunt', 'bay_man', 'bay_elder', 'bay_carp'], flag: ['bay.rained', true] }, mood: 'warm' },
  { id: 'bay_farewell', chapter: 0, when: { point: ['bay_rained', 'bay_parting', 'bay_farewell', 'bay_lamp', 'bay_homecoming'] }, mood: 'warm' },
  { id: 'bay_down', chapter: 0, when: { point: ['bay_down'] }, mood: 'sad' }, // 它回头看见了烧着的村子
  { id: 'bay_hold', chapter: 0, when: { point: ['hold_box', 'hold_bell'] }, mood: 'mystery' }, // 底舱里躲过的人
  { id: 'bay_fire', chapter: 0, when: { point: ['bay', 'bay_intro', 'bay_ask', 'bay_aunt', 'bay_man', 'bay_elder', 'bay_west', 'bay_mast', 'bay_east'] }, mood: 'tense' },
  // 北风山《断桥》：三户人家的小游戏在表末的 zone 行。
  { id: 'north_snatch', chapter: 0, when: { point: ['north_snatch', 'north_bird'] }, mood: 'tense' }, // 盔甲鸟叼走绳头
  { id: 'north_carve', chapter: 0, when: { point: ['north_carve'] }, mood: 'mystery' }, // 老桥柱上刻着的灯塔
  { id: 'north_match', chapter: 0, when: { point: ['bridge'], button: 'fight' }, mood: 'heroic' }, // 桥修好以后和怪力比一场
  { id: 'north_meet', chapter: 0, when: { point: ['north_meet'] }, mood: 'warm' }, // 一个人扛横梁的怪力和驼背的木伯
  { id: 'north_gift', chapter: 0, when: { point: ['north_gift'] }, mood: 'warm' }, // 头巾系到怪力胳膊上
  { id: 'north_ending', chapter: 0, when: { point: ['north_ending'] }, mood: 'warm' }, // 茶棚里的热汤
  { id: 'north_walk', chapter: 0, zone: true, when: { flag: ['north.step', 'walk'] }, mood: 'warm' }, // 木伯自己走过桥
  { id: 'north_play', chapter: 0, zone: true, when: { flag: ['north.play', true] }, mood: 'playful' }, // 赶羊、逗可可多拉、领毽子草
  // 赤岩谷《没有影子的村庄》：村里一直放暖的那首（villageSound），只有井里照出荒地那一刻换成诡异的。
  { id: 'valley_mirror', chapter: 0, when: { point: ['well'], flag: ['valley.mirror', true] }, mood: 'uncanny' },
  { id: 'valley_memory', chapter: 0, when: { point: ['valley_memory'] }, mood: 'sad' }, // 九尾的回忆
  { id: 'valley_dawn', chapter: 0, when: { point: ['valley_dawn'] }, mood: 'warm' }, // 山谷的早晨
  { id: 'valley_home', chapter: 0, when: { point: ['village', 'well', 'valley_enter', 'valley_granny', 'valley_alu', 'valley_kids', 'valley_gu', 'valley_guest', 'valley_note',
    'valley_grave', 'valley_graveside', 'valley_farewell', 'valley_stay', 'valley_send', 'valley_track',
    'valley_door0', 'valley_door1', 'valley_door2', 'valley_door3', 'valley_door4', 'valley_door5'] }, mood: '' }, // 明确保持村子的音乐
  // ---- 第一章《第一次离开家》 ----
  { id: 'ch1_lost', chapter: 1, when: { point: ['lost_pup', 'xiaoman'] }, mood: 'warm' }, // 原地绕圈的小伙伴、找伙伴的小满
  { id: 'ch1_prints', chapter: 1, when: { point: ['lost_prints0', 'lost_prints1'] }, mood: 'playful' }, // 小小的脚印
  { id: 'ch1_hatch', chapter: 1, when: { point: ['hatch_nest'] }, mood: 'celebrate' }, // 第一次见证孵化
  { id: 'ch1_bench', chapter: 1, when: { point: ['station_bench'] }, mood: 'rival' }, // 站台长椅约劲敌战
  // ---- 第二章《被遗弃的伙伴》 ----
  { id: 'ch2_bench_night', chapter: 2, when: { point: ['platform_bench'], night: true }, mood: 'night' }, // 夜里陪栗子看末班车
  { id: 'ch2_waiting', chapter: 2, when: { point: ['chestnut', 'platform_bench', 'ahe_mother', 'letter_pile'] }, mood: 'sad' }, // 等车的站台猫、阿禾的最后一封信
  { id: 'ch2_letters', chapter: 2, when: { point: ['old_mailbox', 'ticket_window'] }, mood: 'mystery' }, // 旧报箱和售票窗口查地址
  { id: 'ch2_morning', chapter: 2, when: { point: ['chestnut_morning'] }, mood: 'warm' }, // 早晨跟上来的栗子
  { id: 'ch2_hound', chapter: 2, when: { point: ['hound'] }, mood: 'tense' }, // 末班车前的巷尾犬
  // ---- 第三章《我们开始不一样了》 ----
  { id: 'ch3_reluctant', chapter: 3, when: { point: ['reluctant'] }, mood: 'sad' }, // 不肯比赛的陶俑兵
  { id: 'ch3_heart', chapter: 3, when: { point: ['heart_talk'] }, mood: 'warm' }, // 古树下的两张折凳：两人说心里话
  { id: 'ch3_rival', chapter: 3, when: { point: ['rival2'] }, mood: 'rival' }, // 根桥上的第二次劲敌战
  { id: 'ch3_glyphs', chapter: 3, when: { point: ['buoy', 'glyph0', 'glyph1', 'glyph2'] }, mood: 'mystery' }, // 半埋的浮标、石环碑文
  { id: 'ch3_stele', chapter: 3, when: { point: ['stele'] }, mood: 'legend' }, // 沉睡的碑王
  // ---- 第四章《没有训练家的城市》 ----
  { id: 'ch4_chase_marks', chapter: 4, when: { point: ['chase_a0', 'chase_a1', 'chase_b0', 'chase_b1'] }, mood: 'playful' }, // 熟悉的小脚印：初始伙伴跟着会馆的伙伴们跑出去玩
  { id: 'ch4_roster', chapter: 4, when: { point: ['roster'] }, mood: 'sad' }, // 认不出训练家的伙伴名册
  { id: 'ch4_fog', chapter: 4, when: { point: ['gear0', 'gear1'] }, mood: 'mystery' }, // 钟楼的旧齿轮
  { id: 'ch4_elders', chapter: 4, when: { point: ['hall_keeper', 'ashore'] }, mood: 'warm' }, // 栖婆婆、老船匠阿岸
  { id: 'ch4_faceless', chapter: 4, when: { point: ['faceless0', 'faceless1', 'faceless2'] }, mood: 'uncanny' }, // 雾里的小小身影（无名者）
  // 城外雾林《雾是谁的家》
  { id: 'fog_enter', chapter: 4, when: { point: ['fog_enter'] }, mood: 'uncanny' }, // 过桥走散
  { id: 'fog_thin', chapter: 4, when: { point: ['fog_thin'] }, mood: 'warm' }, // 雾变薄，两人又看见对方
  { id: 'fog_choice', chapter: 4, when: { point: ['fog_bridge', 'fog_lead'], button: 'straight' }, mood: 'tense' }, // 桥边的争论
  { id: 'fog_challenge', chapter: 4, when: { point: ['fog_lead'], button: 'fight' }, mood: 'tense' }, // 双弹瓦斯挡在前面
  { id: 'fog_track', chapter: 4, when: { point: ['fog_print0', 'fog_print1', 'fog_ditch', 'fog_hollow'] }, mood: 'mystery' }, // 沿脚印找雾面狐
  { id: 'fog_found', chapter: 4, when: { point: ['fog_groom'] }, mood: 'warm' }, // 蹲下来给它梳毛
  { id: 'fog_home', chapter: 4, when: { point: ['fog_lead', 'fog_granny', 'fog_aside', 'fog_bridge', 'fog_fade', 'fog_ending'] }, mood: 'sad' }, // 两处会面、告别和结局
  { id: 'ch4_swarm', chapter: 4, when: { point: ['fog_swarm', 'wujian'] }, mood: 'heroic' }, // 初始伙伴主动出战 / 馆主雾见
  // ---- 第五章《分头行动》 ----
  { id: 'ch5_lab_incident', chapter: 5, when: { flag: ['chapter5.incident', true], region: ['lab_yard', 'room.lab_main', 'room.lab_archive'] }, music: { family: 'cave', variant: 'bare' } }, // 基地出事以后研究所一带的极简配乐（原 chapterMusic）
  { id: 'ch5_gorge_storm', chapter: 5, when: { region: ['thunder_gorge'], sky: '雷雨' }, music: { family: 'mountain', variant: 'thunderstorm' } }, // 雷鸣峡谷下雷雨（原 chapterMusic）
  { id: 'ch5_camp', chapter: 5, when: { point: ['xm_camp'] }, mood: 'rival' }, // 归巢会的峡谷营地
  { id: 'ch5_a_line', chapter: 5, when: { point: ['a_nest', 'a_ring', 'a_tag'] }, mood: 'mystery' }, // A 线：岩架鸟巢、旧纸、笼牌
  { id: 'ch5_b_line', chapter: 5, when: { point: ['b_seal', 'b_memo', 'b_log', 'fusebox'] }, mood: 'tense' }, // B 线：封条、抽屉、档案柜、总闸柜
  { id: 'ch5_rival', chapter: 5, when: { point: ['rival3'] }, mood: 'rival' }, // 断崖铁索桥的第三次劲敌战
  { id: 'ch5_lan', chapter: 5, when: { point: ['lan'] }, mood: 'heroic' }, // 馆主岚
  // ---- 按种类兜底 ----
  { id: 'kind_gym', chapter: 0, when: { kind: ['gym'] }, mood: 'heroic' }, // 道馆面板：大战之前
  { id: 'kind_legend', chapter: 0, when: { kind: ['legend'] }, mood: 'legend' }, // 传说伙伴
  { id: 'kind_boss', chapter: 0, when: { kind: ['boss', 'gym_staff'] }, mood: 'tense' }, // 首领 / 拦路的对手
  { id: 'kind_elite', chapter: 0, when: { kind: ['elite'] }, mood: 'mystery' }, // 追踪隐秘足迹
  // ---- 诡异的地方：条件成立就一直放（不是 zone），离开或条件变了就回到区域音乐。剧情点和种类兜底都优先。
  //      只留给真的不对劲的时候，越少越吓人。 ----
  { id: 'pines_night', chapter: 0, when: { region: ['mist_pines'], night: true, flag: ['school.mood', 'eerie'] }, mood: 'uncanny' }, // 雾松林的夜里，找到阿影之前；之后夜里也是暖的
  { id: 'fog_apart', chapter: 4, when: { region: ['fog_woods'], flag: ['fog', 2] }, mood: 'uncanny' }, // 城外雾林：两人走散、还没重逢（fog_story.fog_level）
  // ---- 任务状态（zone）：整段任务期间都成立的条件。放在最后，剧情点和种类兜底都优先；
  //      每次进区域或刚结束一个剧情点后只放 ZONE_MS（约 90 秒），之后回到区域音乐，免得一首循环十几分钟。 ----
  { id: 'ch1_escort', chapter: 1, zone: true, when: { flag: ['escort.0', 'mapleling'], mine: 'escort.1' }, mood: 'rival' }, // 带走失的小枫回帐篷（只给带着它的人）
  { id: 'ch4_chase', chapter: 4, zone: true, when: { flag: ['chapter4.hold', 'chasing'] }, mood: 'playful' }, // 托球日：追跑进雾林的初始伙伴（按人）
  { id: 'school_eerie', chapter: 0, zone: true, when: { flag: ['school.mood', 'eerie'] }, mood: 'uncanny' }, // 雾里有人数到九：找到第一次之前
  { id: 'school_play', chapter: 0, zone: true, when: { flag: ['school.mood', 'play'] }, mood: 'playful' }, // 捉迷藏玩开了
  { id: 'school_warm', chapter: 0, zone: true, when: { flag: ['school.mood', 'warm'] }, mood: 'warm' }, // 数到十前后
  { id: 'bay_burning', chapter: 0, zone: true, when: { flag: ['bay.phase', 'burn'] }, mood: 'tense' },
  { id: 'bay_raging', chapter: 0, zone: true, when: { flag: ['bay.phase', 'ready'] }, mood: 'tense' },
  { id: 'bay_rain', chapter: 0, zone: true, when: { flag: ['bay.phase', 'rain'] }, mood: 'warm' },
]

// 首领 / 道馆开场短音：spot ID → 章节（决定调性和动机）。传说战另放 legendIntro。
export const BOSS_STINGS = {
  tide: 0, wind: 0, tide_rematch: 0, wind_rematch: 0, road: 0, bay: 0, school: 0, bridge: 0, north_bird: 0, village: 0, ranch_fraud: 0, lake_net: 0,
  maple: 1, hollow: 1,
  afeng: 2, tower_owl: 2, switchyard: 2, hound: 2,
  sandstone: 3, deepwood: 3, stele: 3,
  fog_gym: 4, clocktower: 4, fog_swarm: 4, fog_lead: 4,
  canyon_gym: 5, no07: 5,
}
export const LEGEND_STINGS = ['lake_first', 'suicune', 'raikou', 'entei', 'mew', 'ho-oh', 'elderheart', 'thundrel']

// 取 trip 里的路径，比如 'chapter4.hold'、'escort.0'
function dig(obj, path) {
  let v = obj
  for (const k of path.split('.')) { if (v == null) return undefined; v = v[k] }
  return v
}

// 一行是否命中。ctx：{ scene, point, kind, region, sky, night, trip, badge }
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

// 情绪配乐：返回第一行命中的 { mood, id, zone }，没有则 null。
export function resolveStory(ctx) {
  for (const row of STORY_TRIGGERS) {
    if (!('mood' in row) || !matches(row.when, ctx)) continue
    return row.mood ? { mood: row.mood, id: row.id, zone: !!row.zone } : null
  }
  return null
}
// 任务状态情绪每次只放这么久（毫秒），之后淡回区域音乐；换区域或下一个剧情点后重新计时。
export const ZONE_MS = 90000

// 区域变体（原 chapterMusic 的泛化）：命中 music 行就换变体，否则原样返回 music。
export function variantFor(music, ctx) {
  for (const row of STORY_TRIGGERS) if (row.music && matches(row.when, ctx)) return { ...row.music }
  return music
}

// 赤岩谷的旧村子自己的声音：{ music, beds }，不在村里（或故事结束以后）返回 null。
// 说话声、勺子声随着故事一层层安静下来，最后只剩风；曲子在选择时放慢，散去时停住。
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

const isNight = minutes => Math.abs((minutes ?? 720) / 60 - 12) > 5

// 跨包记住上一次在野外看到的剧情点和地点，用来判断「刚从道馆面板进了战斗」。
const memo = { spots: null, point: null, at: 0, fight: '', zone: '', zoneSince: 0 }
const clock = () => (globalThis.performance ? performance.now() : Date.now())

/**
 * storyScene(scene, state, me, regionIds) → 加了 story / coast 的场景（或原样）。
 *  scene 是 game.js fieldScene() 的结果（可能是 null）；选初始伙伴时 scene 为 null，这里换成程序化的伙伴主题。
 */
export function storyScene(scene, state, me, regionIds = [], now = clock()) {
  const kind = state?.scene?.kind
  if (kind === 'pick') {
    const hit = resolveStory({ scene: 'pick' })
    return hit ? { mode: 'title', story: hit.mood, storyId: hit.id } : scene
  }
  if (!scene) return scene
  if (kind === 'wildResult') {
    const hit = resolveStory({ scene: 'wildResult', badge: !!state.scene.badge })
    return hit ? { ...scene, story: hit.mood, storyId: hit.id } : scene
  }
  if (kind !== 'field') return scene
  memo.fight = '' // 回到野外：下一场战斗可以再响开场音
  const s = state.scene, trip = s.trip
  const region = state.players?.[me]?.region
  const regionId = regionIds[region]
  const point = trip?.point
  const spot = point && trip.spots?.find(x => x.id === point.id)
  if (trip && point) { memo.spots = trip.spots || null; memo.point = point.id; memo.at = now }
  const buttons = point?.buttons?.map(b => b[0])
  const ctx = { scene: 'field', point: point?.id, kind: spot?.kind, region: regionId, sky: trip?.sky, night: isNight(s.minutes), trip, me, buttons }
  let hit = resolveStory(ctx)
  if (point) memo.zone = '' // 剧情点（对话、面板）算一个新的剧情节点：之后的任务状态情绪重新计时
  if (hit?.zone) {
    const key = hit.id + '|' + regionId
    if (memo.zone !== key) { memo.zone = key; memo.zoneSince = now }
    else if (now - memo.zoneSince > ZONE_MS) hit = null
  } else if (!point) memo.zone = ''
  const out = { ...scene }
  if (COAST_ZONES.includes(regionId)) out.coast = true
  // 沉船湾还有屋子烧着：垫一层火声。
  if (trip?.bay?.houses?.some(h => h === 'burning' || h === 'collapsed' || h === 'charred') && !(trip.bay.scene?.kind === 'rain' && trip.sky === '阵雨')) out.burning = true
  // 北风山的桥修好了：山里的风声变小。
  if (['soup', 'done'].includes(trip?.north?.step)) out.calm = true
  if (hit) { out.story = hit.mood; out.storyId = hit.id }
  return out
}

/**
 * fightSting(state, now) → { cue, chapter, kind } | null
 * 进入战斗的那一包调用。只有刚在野外看到过剧情点（10 秒内），且战斗的 trial 名字对得上那片区域的
 * 首领 / 道馆 / 传说 spot 时才返回；同一场战斗只返回一次，重连回到战斗里不会再响。
 */
export function fightSting(state, now = clock()) {
  const s = state?.scene
  if (!s || s.kind !== 'wildFight') { memo.fight = ''; return null }
  const key = (s.trial || '') + '|' + (s.key || '')
  if (memo.fight === key) return null
  memo.fight = key
  if (!s.trial || !memo.spots || now - memo.at > 10000) return null
  const spot = memo.spots.find(x => x.name === s.trial) || memo.spots.find(x => x.id === memo.point && x.form === s.key)
  if (!spot) return null
  if (LEGEND_STINGS.includes(spot.id)) return { cue: 'legendIntro', chapter: 0, kind: 'legend' }
  if (Object.hasOwn(BOSS_STINGS, spot.id)) return { cue: 'bossIntro', chapter: BOSS_STINGS[spot.id], kind: spot.kind === 'gym' ? 'gym' : 'boss' }
  return null
}
export function _resetMemo() { memo.spots = null; memo.point = null; memo.at = 0; memo.fight = ''; memo.zone = ''; memo.zoneSince = 0 }

// 服务端提示文字 → 音效。顺序即优先级；都没命中放原来的 notice。
export const NOTICE_CUES = [
  [/委托已开启|接受.*委托/, 'questAccept'],
  [/迷路的伙伴回家了|最后一封信读完了|拆穿了|退回 \d+ 金币|小羊回家/, 'questComplete'],
  [/^(天亮了|镇上的灯亮了)。$/, 'heal'], // 只有睡到早上 / 等到夜里（life.rest）发这两句；第二章的「天亮了。柿子巷口…」是剧情，不算休息
  [/衣柜 \+|获得时装|收进了纪念册|已加入队伍或寄放/, 'keyItem'],
  [/找到了|精灵球 \+|地图上多了一条路|折给了你/, 'itemGet'],
  [/扑了过来|走了过来，准备挑战你/, 'encounter'],
  [/跑进了草丛/, 'getUp'],
  [/树叶沙沙响/, 'treeShake'],
  [/石头下有|石缝里/, 'rockSearch'],
  [/水下闪过|跳回了?水里/, 'splash'],
  [/沙沙|什么也没/, 'rustle'],
]
export function noticeCue(text) {
  const t = String(text || '')
  for (const [re, cue] of NOTICE_CUES) if (re.test(t)) return cue
  return 'notice'
}

// 对话逐句的提示音按说话人分三种：旁白（轻）、伙伴（啾啾的滑音）、人（方波哔哔）。
// names 是伙伴名（map.names / map.forms 的值）；剧情里会说话的伙伴名单另外列上，免得还没加载图鉴时认错。
const CREATURE_SPEAKERS = ['电龙', '水君', '拉普拉斯', '卡比兽', '栗子', '小枫', '咩利羊', '小卷', '阿影', '九尾']
export function talkVoice(speaker, names) {
  if (!speaker || speaker === '旁白') return 'narrator'
  if (CREATURE_SPEAKERS.includes(speaker)) return 'creature'
  if (names) for (const k in names) if (names[k] === speaker) return 'creature'
  return 'person'
}

// 走路音效：脚步（按地面）、撞墙（按住方向却没挪动）。状态放在模块里，每包调一次，不分配新对象。
// 地图字符：'=' 道路石板、'+' 木桥，其余按区域外观（沙滩、雪地、岩石地）或草地；室内是木地板。
const steps = { x: 0, y: 0, t: -1e9, moving: false, stuckSince: -1, bumpAt: -1e9, region: -1 }
// look 是区域外观（regions.LOOKS）：沙滩（detail shells）、雪地、不长草的岩石地（soil）用沙沙的脚步。
export function surfaceFor(ch, indoor, look) {
  if (indoor) return 'wood'
  if (ch === '+') return 'bridge'
  if (ch === '=') return 'stone'
  if (ch === ',' || look && (look.detail === 'shells' || look.detail === 'snow' || look.soil)) return 'sand'
  return 'grass'
}
// 任务完成：trip.story 里多了一条剧情步骤（journey.STEPS 的 bay / school / … 解开），
// 或同一区域里某个 story 种类的剧情点从未完成变成完成。刚连上 / 换区域时只记基线，不响。
const quests = { steps: -1, done: new Set(), region: -1, seen: null }
export function questSfx(trip, region, beep) {
  if (!trip) return ''
  // 赤岩谷的结局不是「任务完成」：那一刻只该有风声。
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

/**
 * fieldSfx(p, a, rows, tile, indoor, beep, look, now) → 本次放了哪个音效（'step' / 'bump' / 'questComplete' / ''），给测试看。
 *  p：自己的玩家（pos、moving、sneak、region）；a：state.scene；rows：地图行；beep：field.js 的 beep(cue, sec, delay, opts)。
 */
export function fieldSfx(p, a, rows, tile, indoor, beep, look, now = clock()) {
  if (!p || !p.pos) return ''
  const quest = questSfx(a?.trip, p.region, beep)
  const [x, y] = p.pos
  if (p.region !== steps.region) { steps.region = p.region; steps.x = x; steps.y = y; steps.stuckSince = -1; return '' }
  const moved = Math.hypot(x - steps.x, y - steps.y)
  let out = ''
  if (p.moving && moved < 0.5) {
    // 按着方向但位置没动：撞到墙。持续 250 ms 才算，之后最多 0.7 秒响一次。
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
