# Ideas

**Nothing on this page exists in the game.** Pick something, change it, or bring your own idea. Open an
issue before you start something big, so that two people do not build the same thing.

How to build: [Writing an episode](../adventure/docs/episodes.md) for stories,
[Creatures and moves](creatures_and_moves.md) for creatures, [Identities](identities.md) for their
special rules.

## Story

These plans are written out in Chinese, each with an English summary:

| Idea | Page |
| --- | --- |
| Chapters 2 to 5 and the ending. The scripts are written; the maps, still from an older version, are closed for roadworks and wait for somebody to build the stories | [Main line](../adventure/docs/story_main_line.md), [Hat Village](../adventure/docs/story_hat_village.md), [Mist Harbour](../adventure/docs/story_fog_harbor.md), [Night train](../adventure/docs/story_night_train.md), [Dawnbud](../adventure/docs/story_dawnbud.md), [Homecoming](../adventure/docs/story_homecoming.md) |
| New designs for the Sandstone, Deepwood, Fog Harbour and Canyon gyms, and an eighth gym at the lighthouse | [Gyms](../adventure/docs/story_gyms.md) |
| More mounts: Machamp, Skarmory for flying, Arcanine, and later Dodrio, Charizard and others | [Mounts](../adventure/docs/story_mounts.md) |
| More legendary encounters, a hide-and-seek with Mew, Mewtwo in the laboratory, a journal page of rumours | [Legends](../adventure/docs/story_legends.md) |

The main line is newer than the lists below. Where they differ, follow the main line.

A smaller idea is a story of its own for each evolution line, like those of Snorlax, Gyarados, Gengar,
Machamp and Ninetales.

## New areas

| Area | Character |
| --- | --- |
| Snow camp and frozen falls | Mountains with few, bell-like notes. A camp of researchers |
| Volcano and lava tunnel | A cave with heavy percussion. Hot springs near the crater |
| White mist plain | Dreamlike. The piano tune of the opening returns |
| Deep reef and undersea ruins | Reached by diving. A buried rescue station |
| Victory road and summit plateau | Four paths from other regions meet here. The championship is held here |

Every new area needs entries in `adventure/server/world/zones.py`, terrain, wild partners and a reason to
come back.

## Creatures

New creatures are our own. Their names must not match or nearly match an existing Pokémon in English or
Chinese, and their shapes must not be recoloured versions of one. The generators in
`adventure/tools/art_gen/` show how the present ones are drawn.

Temperaments are those of the story: friendly, curious, playful, lazy, shy and fierce. Keep fierce ones
rare, about one in six.

**Snow and fire**

| Working name | Idea | Type | Temperament | Home |
| --- | --- | --- | --- | --- |
| 雪团鼬 Snowferret | Tunnels through snow with only its tail showing | Ice | Playful | Snow camp |
| 雪绒兔 Fluffhare | Ears like two snowballs | Ice | Friendly | Snow camp |
| 冰柱蝠 Iciclebat | Looks like an icicle when it hangs | Ice / Flying | Shy | Cave behind the falls |
| 霜铃花 Frostbell | A frosted flower bud that rings in the wind | Ice / Grass | Lazy | Frozen falls |
| 浮冰熊 Floebear | A bear with an ice floe on its back | Ice / Fighting | Fierce | Frozen falls |
| 霜须猞猁 Rimelynx | Frost on ears and whiskers | Ice / Fairy | Curious | Frozen falls at night |
| 炉渣蜗 Slagsnail | A shell of cooled slag that glows in the cracks | Fire | Lazy | Crater |
| 灰烬鸟 Ashwing | Sparks fall when it shakes its tail | Fire / Flying | Playful | Crater |
| 火山蛙 Calderafrog | Sits in hot springs and steams | Fire / Water | Curious | Hot springs |
| 炭爪蜥 Cinderclaw | Red-hot claws | Fire / Rock | Fierce | Lava tunnel |
| 烟囱鼹 Fumole | A nose like a small chimney | Fire / Ground | Shy | Lava tunnel |
| 黑曜龟 Obsidturtle | A shell of one piece of obsidian | Fire / Steel | Lazy | Deep lava tunnel |

**Mist and memory**

| Working name | Idea | Type | Temperament | Home |
| --- | --- | --- | --- | --- |
| 影子犬 Shadepup | A puppy that is only a shadow and follows your feet | Dark | Friendly | Mist plain |
| 拾忆鸟 Keepsparrow | Collects shiny things. Old buttons lie in its nest | Normal / Flying | Curious | Mist plain |
| 回声蝶 Echowing | Its wing pattern repeats the last sound | Psychic / Bug | Friendly | Mist plain |
| 空壳蟹 Hollowcrab | An empty shell with mist living inside | Water / Ghost | Curious | Shipwreck Bay |
| 雾铃 Mistchime | Wind chimes that ring by themselves in the mist | Fairy / Psychic | Playful | Mist plain |
| 遗忘鱼 Lethefin | Forgets the way after each lap | Water / Psychic | Lazy | Starfall Lake |
| 噬声鸮 Hushowl | Everything falls silent where it flies | Dark / Flying | Fierce | Mist plain at night |
| 褪色魂 Sepiawisp | A light in the colours of an old photo | Ghost | Shy | Near the photo studio |
| 锈齿灵 Gearghost | A rusty gear that came alive in a machine | Steel / Ghost | Fierce | Old machine |
| 星砂水母 Stardrift | A floating jellyfish full of star sand | Water / Fairy | Shy | Mist plain on clear nights |

**Deep water**

| Working name | Idea | Type | Temperament | Home |
| --- | --- | --- | --- | --- |
| 气泡章鱼 Bubblepus | Hides behind its own bubbles | Water | Playful | Deep reef |
| 盐晶鸥 Saltgull | Salt crystals on its feathers | Water / Flying | Playful | Above the reef |
| 磷光海蝓 Lumislug | A row of glowing spots | Water / Fairy | Friendly | Deep reef |
| 沉锚蟹 Anchorab | One claw is a rusty anchor | Water / Steel | Lazy | Undersea ruins |
| 海萤 Seaglow | Tiny lights that form patterns in a swarm | Water / Bug | Shy | Undersea ruins |
| 灯笼鮟鱇 Glowangler | Its lamp looks like an old ship's lantern | Water / Electric | Curious | Undersea ruins |
| 珊瑚骑士 Coralance | A small fish knight with a coral lance | Water / Rock | Fierce | Deep reef |
| 潮汐海马 Tidehorse | A mane of breaking waves | Water / Dragon | Friendly | Deep reef |
| 深渊鳗 Abysseel | Only its eyes show in the cracks | Water / Dark | Fierce | Undersea ruins |
| 遗迹守像 Ruinward | A statue with the badge of the rescue team | Rock / Psychic | Lazy | Undersea ruins |
| 古贝 Relicshell | A small lamp shines in its shell | Rock / Water | Shy | Deep in the ruins |

**High country**

| Working name | Idea | Type | Temperament | Home |
| --- | --- | --- | --- | --- |
| 云雀骑 Skylark | A lark with tail feathers like reins | Flying | Friendly | Plateau path |
| 星辉鼠 Starmouse | The spots on its back form constellations at night | Electric / Fairy | Playful | Plateau path |
| 高山牦 Highyak | Hair down to the ground, room for two riders | Normal / Ice | Lazy | Plateau path |
| 铠甲犰狳 Platedillo | Plates like stacked iron tiles | Ground / Steel | Lazy | Victory road |
| 灯石萤 Cavelume | A glowing ore for a belly | Bug / Rock | Friendly | Victory road |
| 洞穴巨蚁 Vaultant | Jaws like an archway | Bug / Steel | Fierce | Victory road |
| 晶石蜥 Prismlizard | Splits light into colours | Rock / Fairy | Shy | Deep in victory road |
| 岩冠狮 Crestlion | A mane of stone slabs | Rock / Fighting | Fierce | Plateau path |
| 雪冠鹫 Peakvulture | A white tuft like snow on its head | Flying / Dark | Curious | Plateau path |
| 山岚龙 Mistdrake | A thin dragon with scales like mountain haze | Dragon / Flying | Shy | Plateau path in mist |
| 古岩巨人 Monolith | A boundary stone that stood up | Rock | Lazy | End of victory road |

Check every name on this page before you use it.

**Legends**

| Working name | Idea | Type | How to meet it |
| --- | --- | --- | --- |
| 凝霜鹤 Rimecrane | A crane of frost | Ice / Flying | Read the researchers' diary on a snowy night above the falls |
| 潮灯鲸 Beaconwhale | A whale with a lighthouse of bone | Water / Electric | After the ending, in Shipwreck Bay |
| 誓羽 Oathwing | A white bird with two tail feathers tied in a knot | Flying / Fairy | After the championship |

## Bosses with a reason

- A Floebear mother guards the ruins of the camp. Her cub is under the wreckage, and so is the diary.
- An old Obsidturtle blocks the lava tunnel. Spring water cools the ground during the battle.
- A Relicshell protects the last rescue lamp. It moves aside once three lamps are lit.
- A Monolith marks the border of the plateau. Beating it opens a shorter way.

## New kinds of battle

- **Remembering.** The first partner has forgotten its trainer. No signature moves and no catching: players
  defend and show things from their own journey, such as the place where they met.
- **Rescue.** Two players bring people out of a collapsing building in several waves.
- **Four champions**, one after another, then a last battle between the two travellers.
- **A forge gym** with a bell founder as its leader.

## Exploring

- Partners that carry a lamp into dark caves, and partners that dive.
