# Game music

The three long tracks were copied from the owner's other game, Evo Expedition,
with the owner's explicit permission for this game.
The owner states that they made them with Suno on a paid plan. Suno grants commercial
use rights for songs made while subscribed to a paid plan:
https://help.suno.com/en/articles/2416769
The owner releases them under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/), like the other project audio.
Embedded tags were removed from the files; the audio data is unchanged.

| Local file | Evo Expedition source | Use |
| --- | --- | --- |
| `menu.mp3` | `assets/audio/music/usergen_menu_welcoming.mp3` | Menu and non-battle screens |
| `battle.mp3` | `assets/audio/music/usergen_battle_curious_discovery.mp3` | Solo easy/normal battle |
| `battle_hard.mp3` | `assets/audio/music/usergen_boss_adventures_pulse.mp3` | Hard and online battle |

The result cues are also copied from that game's audio assets. Both are CC0:

| Local file | Work / author | Source |
| --- | --- | --- |
| `victory.ogg` | Glorious victory fanfare NES, congusbongus | https://opengameart.org/content/glorious-victory-fanfare-nes |
| `defeat.ogg` | Game Over (8-bit style), Aszura | https://opengameart.org/content/game-over-8-bit-style |

`scripts/audio/music_player.gd` loops the three long tracks and plays the result
cues once. Music volume is stored independently from sound effects in the local
settings; the existing mute control applies to both.
