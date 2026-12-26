"""Things to do at Starfall Lake that need words or a state of their own (see map_play.py)."""
from activities.tide_play import DOORS

# The house the two brothers have divided: whoever knocks on one half hears about the other. By day the
# lines take turns, at night there is one.
DOORS.update({
    'lake_halves_blue': (
        ('「没人。」门里说，「要找会钓鱼的，这边。要找会吹牛的，隔壁。」',
         '「轻点敲，墙薄。……隔壁听见了又要说我吵。」',
         '「鱼是我的。」门里停了一下，「你问的不是这个？那没事了。」'),
        '「睡了。隔壁打呼噜，你去敲他那边。」'),
    'lake_halves_red': (
        ('「在呢，在修窗户。隔壁那扇是好的，他就是不肯借我锤子。」',
         '「你先敲的哪边？……算了，不用告诉我。」',
         '「鱼是我的。」门里停了一下，「他那边是不是也这么说？」'),
        '「睡了睡了。打呼噜的是隔壁，不是我。」'),
})
