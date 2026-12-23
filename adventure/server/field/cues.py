"""Sounds of the notices on the map, chosen by what the notice says.

A story may name the sound itself: self.notice(i, text, cue='itemGet'). Stories written in another
language than Chinese have to, because the table reads the Chinese text. The names are sounds of
web/audio.js; 'notice' is the plain one.
"""
import re

# In order of priority.
CUES = [(re.compile(pattern), cue) for pattern, cue in (  # i18n: skip
    (r'委托已开启|接受.*委托', 'questAccept'),  # i18n: skip
    (r'集章卡盖上了|最后一封信读完了|拆穿了|退回 \d+ 金币|小羊回家', 'questComplete'),  # i18n: skip
    # Only resting (life.rest) sends exactly these. The similar line in chapter 2 is story.
    (r'^(天亮了|镇上的灯亮了)。$', 'heal'),  # i18n: skip
    (r'挂进衣柜|获得时装|收进了(纪念册|手记)|已加入队伍或寄放', 'keyItem'),  # i18n: skip
    (r'找到了|送来 \d+ 个精灵球|地图上多了一条路|折给了你', 'itemGet'),  # i18n: skip
    (r'扑了过来|走了过来，准备挑战你', 'encounter'),  # i18n: skip
    (r'跑进了草丛', 'getUp'),  # i18n: skip
    (r'树叶沙沙响', 'treeShake'),  # i18n: skip
    (r'石头下有|石缝里', 'rockSearch'),  # i18n: skip
    (r'水下闪过|跳回了?水里', 'splash'),  # i18n: skip
    (r'沙沙|什么也没', 'rustle'),  # i18n: skip
)]


def cue_for(text):
    return next((cue for pattern, cue in CUES if pattern.search(text)), 'notice')
