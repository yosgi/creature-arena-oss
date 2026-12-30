"""The people, creatures and hands-on things in the houses of Maple town, in Sprout Biotech and in the
fishing village.

Only data; stories/homes.py holds the rules. The furniture of each house is in world/furniture.py,
and web/rooms/ draws what is listed here. Places are at least three cells apart and three from the
door (tests/test_layout.py).
"""
from world.regions import Z

# The huts of the fishing village, in the order of bay_data.HOUSES.
BAY_ROOMS = tuple(Z('room.'+k) for k in ('bay_gate', 'bay_street', 'bay_east', 'bay_inlet',
                                         'bay_shore'))

# Who lives there: room, cell, name, look, outfit, lines in turn, and the present given once to
# both trainers.
HOSTS = {
    'home_tea': ('room.maple_tea', 8, 5, '茶爷爷', 0, 'grandpa', (
        '「坐，坐。茶要慢慢喝，话也慢慢说。」',
        '「旧茶壶给了可达鸭。它戴着去赶过三次集，回来都有人问在哪儿买的。」',
        '「一个人喝茶是解渴。两个人喝，才叫喝茶。」'), 'bread'),
    'home_candy': ('room.maple_candy', 5, 5, '糖糖', 5, 'rose_dress', (
        '「欢迎！先尝，再挑，挑不出来就再尝。」',
        '「宝宝丁说只睡五分钟。那是昨天的事了。」',
        '「糖饼婆婆是我师父。她教我的第一课：给孩子的那块，永远多浇一圈。」'), 'snack'),
    'home_post': ('room.maple_post', 8, 5, '老邮差', 1, 'conductor', (
        '「信我不看，可是信封会说话。这一封，写的人笑了。」',
        '「波波第一天上班，把信都送回了寄信人家里。大家收到自己的信，还挺高兴。」',
        '「有话想说？写下来。走路的话会忘，信不会。」'), 'ball_feather'),
    'home_florist': ('room.maple_florist', 8, 5, '花婶', 3, 'green_dress', (
        '「随便看，随便闻。打喷嚏也没关系，它们当是在鼓掌。」',
        '「有人来买花道歉，有人来买花道谢。我都多给一枝，叫『还有以后』。」',
        '「浇水不用多。你站在旁边陪一会儿，它就长。」'), ''),
    'home_stars': ('room.maple_stars', 8, 5, '看星星的阿衡', 2, 'wizard', (
        '「白天也看得见。把圆顶一合，星星就以为天黑了。」',
        '「我给一颗星起了我奶奶的名字。它不太亮，可是每天都在。」',
        '「月亮伊布比我准时。它一抬头，我就知道该开灯了。」'), 'ball_night'),
    'home_flats': ('room.maple_flats', 7, 5, '楼长婆婆', 4, 'granny', (
        '「这楼里住着九户人家，加一只卡蒂狗，它也交房租，交的是网球。」',
        '「谁家做了好吃的，香味先上楼，人再上楼。」',
        '「灯坏了找我，睡不着也找我。我这儿有热牛奶。」'), 'bread'),
    'home_lanterns': ('room.maple_lanterns', 2, 5, '灯笼姐姐', 6, 'festival', (
        '「灯笼不怕小。小的那盏，照得见回家的那一步。」',
        '「糊歪了也别拆。歪的那盏最好认，一眼就知道是谁家的。」',
        '「六尾帮我点灯，我帮它梳尾巴。梳到第四条，它就睡着了。」'), ''),
    'home_clock': ('room.maple_clock', 2, 6, '守钟人', 7, 'grandpa', (
        '「听见了吗？它走得不快也不慢。急的都是人。」',
        '「小火车和我对表。它晚一分钟，我就晚一分钟，全镇谁也没迟到。」',
        '「想敲就敲一下。钟挂在那儿，就是想让人听见。」'), 'compass'),
    'home_toys': ('room.maple_toys', 8, 5, '玩具叔叔', 2, 'baker', (
        '「都可以摸。没被抱过的玩具，才容易坏。」',
        '「皮丘每天都来上班，坐一天火车，下班了还舍不得走。」',
        '「小时候我最想要的那个玩具，店里没有。所以我就自己开了这家店。」'), ''),
    'home_depot': ('room.maple_depot', 3, 5, '站里的大叔', 1, 'explorer', (
        '「慢一点没关系，别摔着。你别摔着，包裹也别摔着。」',
        '「有个包裹寄了三年，换了四个地址，昨天终于有人签收了。我们全站鼓了掌。」',
        '「腕力什么都搬得动，就是搬不动说再见。司机一走，它就蹲在门口。」'), 'balls'),
    'home_greenhouse': ('room.maple_greenhouse', 8, 5, '小禾', 4, 'labcoat', (
        '「这里全年都是春天。冬天来的人，都不肯回去。」',
        '「走路草晚上会偷偷散步。早上每个花盆都有人，就是换了位置。」',
        '「种坏过很多。它们都在后面的肥料堆里，又变成了别的花。」'), 'salve'),
    # The fishing village after the fire.
    'home_bay0': ('room.bay_gate', 5, 5, '贝姨', 3, 'blue_dress', (
        '「回来得正好！碗自己拿，哪只顺眼拿哪只。」',
        '「灶是第一个修好的。大家说，先让屋子冒烟，冒这种烟。」',
        '「有一天傍晚，暴鲤龙把头伸到窗边。它不吃鱼，它是来闻汤的。」'), 'tonic'),
    'home_bay1': ('room.bay_street', 5, 5, '织网婆婆', 7, 'granny', (
        '「那天的火，烧掉了三张网。你看，又织回来两张了。」',
        '「网眼我织得大。小鱼小虾，让它们再长一年。」',
        '「给大钳蟹织了条围巾。它舍不得戴，天天夹着。」'), 'bait'),
    'home_bay2': ('room.bay_east', 4, 5, '木匠阿桥', 1, 'explorer', (
        '「这间烧得最厉害，所以修得最久。你听，门关上的声音，多踏实。」',
        '「每一根木头都是大家抬来的。有一根特别长，是暴鲤龙从海里顶上来的。」',
        '「房子不怕旧，怕没人回来。」'), ''),
    'home_bay3': ('room.bay_inlet', 2, 5, '小螺', 5, 'green_dress', (
        '「嘘——把耳朵贴近一点。每个贝壳里的海都不一样。」',
        '「最小的那只鲤鱼王，我也认得它。它跳起来的时候总是歪向左边。」',
        '「我把那天的事写下来，装进瓶子里了。最后一句是：后来大家都没事。」'), 'bait'),
    'home_bay4': ('room.bay_shore', 5, 5, '守灯的海叔', 2, 'fisher', (
        '「船回来之前，这盏灯不睡。船回来之后，我再睡。」',
        '「下大雨那晚灯灭了，是暴鲤龙的眼睛照着大家回来的。真的，我看见了。」',
        '「灯笼鱼是自己游来的。它说这儿缺一盏灯，那就它来。」'), 'ball_night'),
    # The upper floors of Sprout Biotech. Their lines grow a little stranger floor by floor.
    'sprout_guide': ('room.sprout_showroom', 11, 9, '讲解员', 4, 'suit', (
        '「欢迎来到明天！在这里，等待已经过时了。」',
        '「小朋友最爱问：睡一觉就长大，那第二天它还认得我吗？……手册上没有这一条。」',
        '「我家那只长得可慢了。我还没舍得带它来。」'), ''),
    'sprout_child': ('room.sprout_showroom', 6, 8, '来参观的小妹妹', 5, 'rose_dress', (
        '「妈妈说，它明天就能长得比我高。」',
        '「可是我的围巾才织到一半。是按现在的它量的。」',
        '「波克比，你慢慢来，好不好？」'), ''),
    'sprout_clerk': ('room.sprout_archive', 12, 6, '档案员', 6, 'suit', (
        '「每一位伙伴都有号码。名字？名字那一栏……一直没有人让我填。」',
        '「收到的信也归这里。上面说，放好就行，不用回。」',
        '「我把每一封都看过了。总得有个人看过。」'), ''),
    'sprout_night': ('room.sprout_archive', 13, 9, '上夜班的人', 2, 'labcoat', (
        '「六楼的灯从来不关。关了，我怕找不到路。」',
        '「半夜电梯会自己下去一趟。大概是去喝水吧。」',
        '「你们玩完早点回家。真好，还有人在家等。」'), 'bread'),
    'sprout_gardener': ('room.sprout_roof', 13, 6, '老花匠', 7, 'grandpa', (
        '「这棵小树是老板亲手种的，十年了。她不许人催，连肥料也不让放。」',
        '「楼下什么都快。就这一棵，她说慢慢来。」',
        '「她有时候晚上上来坐一会儿，带两只杯子。」'), 'lure'),
}

# Things to do: room, cell to stand at, name, verb, and the lines it answers with in turn.
THINGS = {
    'home_pour': ('room.maple_tea', 5, 5, '热茶', '倒一杯', (
        '枫叶茶。先是一点点苦，后来甜很久。',
        '茶叶在杯子里慢慢站起来，像刚睡醒。',
        '白气绕了一圈，在你鼻尖上停了一下。')),
    'home_taste': ('room.maple_candy', 2, 4, '糖罐', '尝一颗', (
        '草莓味。舌头变红了，不信照照镜子。',
        '薄荷味。吸一口气，像站在北风山顶上。',
        '「猜」味。先是橘子，然后是爆米花，最后好像是……秋天？',
        '枫糖味。粘牙。这一会儿你说话都是甜的。')),
    'home_floss': ('room.maple_candy', 8, 4, '棉花糖机', '卷一团', (
        '卷好了！比你的脑袋还大。',
        '一朵粉色的云，拿在手里走。')),
    'home_letter': ('room.maple_post', 5, 5, '明信片', '写一张', (
        '「今天看见一片很像你的云。」',
        '「糖饼给你留了一半。真的是一半。」',
        '「下次走慢一点，我想跟你一起看完那段路。」',
        '「没什么事，就是想写给你。」')),
    'home_seedling': ('room.maple_florist', 2, 5, '小苗', '浇浇水', (
        '咕咚，咕咚。叶子上挂着一颗水珠，亮亮的。',
        '它晃了晃，像在说谢谢。')),
    'home_scope': ('room.maple_stars', 3, 6, '大望远镜', '看一看', (
        '茶壶座。壶嘴朝着东边，所以那边的早晨总是先热起来。',
        '小火车座。七节车厢，最后一节总是跑得慢一点，前面的都在等它。',
        '两个人座。两颗星挨得很近，离得再远的人看过去，它们也还是在一起。')),
    'home_bells': ('room.maple_flats', 3, 4, '门铃', '按一户', (
        '201：「门没锁！锁上的是冰箱。」',
        '103：「稍等……是找我的，还是找我家胖丁的？找它要预约。」',
        '302：「你听，这一段笛子我吹对了！你再按一次，我就又紧张了。」',
        '204：「楼下的？上来吃饭！什么，你是谁？没关系，也上来吃饭。」')),
    'home_light': ('room.maple_lanterns', 5, 5, '灯笼', '点一盏', (
        '六盏灯都亮着。它们一起晃了晃，墙上的影子也跟着跳舞。',)),
    'home_ring': ('room.maple_clock', 5, 5, '钟绳', '敲钟', (
        '当——屋顶上的鸽子飞了一圈，又落回原来的地方。',
        '当——声音走过了桥，走过了河，一直走到车站。',
        '当——有人在街上抬起头，笑了一下。')),
    'home_windup': ('room.maple_toys', 5, 5, '发条玩具', '上发条', (
        '小鼓手出发了！咚，咚，咚，一步一下。',
        '铁皮蜗牛出发了。别催它，它在赶路。',
        '跳跳蛙出发了！一、二……它自己多跳了一下。')),
    'home_stamp': ('room.maple_depot', 7, 4, '包裹', '盖个章', (
        '啪！「小心轻放」。',
        '啪！「里面是蛋糕」。',
        '啪！「请微笑签收」。')),
    'home_mist': ('room.maple_greenhouse', 5, 5, '喷雾阀', '拧开', (
        '细细的水雾落下来，叶子沙沙地响。彩虹！就在你手边。',
        '整个温室都舒了一口气。')),
    'home_soup': ('room.bay_gate', 2, 4, '大锅', '搅一搅', (
        '姜、萝卜、一大把葱。勺子一转，香味就跑出门了。',
        '咕嘟咕嘟。锅底沉着一只勺子，是昨天那只。')),
    'home_net': ('room.bay_street', 2, 4, '渔网', '补一个结', (
        '绕一圈，穿过去，拉紧。这个结歪了一点，婆婆说：「歪的更牢。」',
        '又补好一格。大钳蟹在旁边用力地点头。')),
    'home_print': ('room.bay_east', 7, 4, '白墙', '印个手印', (
        '你的手印还在墙上。旁边多了一个小小的爪印。',)),
    'home_shell': ('room.bay_inlet', 5, 5, '贝壳风铃', '碰一碰', (
        '叮——像早上的第一个浪。',
        '咚——像船碰到了码头。',
        '呼噜噜——像很大的朋友在睡觉。')),
    'home_lamp': ('room.bay_shore', 2, 4, '窗台灯', '点亮', (
        '灯还亮着。远处有一条船晃了晃，像在挥手。',)),
    # Sprout Biotech.
    'sprout_badge': ('room.sprout_lobby', 2, 9, '访客证机', '拍一张', (
        '滴——访客证：今天的客人，和今天的伙伴。', '滴——照片里，伙伴正好打了个哈欠。',
        '滴——有效期：玩到开心为止。')),
    'sprout_wave': ('room.sprout_checkup', 10, 9, '排队的伙伴', '打个招呼', (
        '没有一只回头。最后那只的尾巴，偷偷摇了一下。', '你小声说了句「加油」。有一只耳朵动了动。')),
    'sprout_pudding': ('room.sprout_canteen', 15, 4, '取餐铃', '按一下', (
        '叮！布丁抖了抖，像在点头。', '叮！「今天限一个。……好吧，两个。」')),
    'sprout_sample': ('room.sprout_showroom', 16, 8, '营养膏', '尝一点', (
        '没有味道。再尝一口，还是没有。', '伙伴闻了闻，把脸转开了，又看了看你的口袋。口袋里有糖饼。')),
    'sprout_copy': ('room.sprout_archive', 3, 8, '复印机', '按一下', (
        '嗡——吐出一张纸：伙伴的鼻子，特大号。', '嗡——吐出一张纸：两只手，贴在一起。',
        '嗡——吐出一张纸：一个爪印。它自己按的。')),
    'sprout_tree': ('room.sprout_roof', 8, 8, '小树', '浇浇水', (
        '水慢慢地渗下去。它一点也不急。', '一片新叶子，比指甲还小。', '风一吹，它晃了晃，好像长高了一点点。也可能没有。')),
    'sprout_view': ('room.sprout_roof', 16, 8, '望远镜', '看一看', (
        '小火车绕着镇子转，像一条会冒烟的项链。', '老茶屋的窗户亮着，有人朝这边举了举杯子。',
        '湖的那一头，灯塔一闪，一闪。')),
}

SEEDLING = 'home:seedling'  # how often the seedling was watered, up to GROWN
GROWN = 3
GROWING = ('两片小叶子伸开了！', '花苞鼓起来了，像握着一个小拳头。', '开了！是一朵颜色像傍晚的花。')
LANTERNS = 'home:lanterns'  # lanterns lit in the shop, up to LIT
LIT = 6
LIGHTING = ('第一盏亮了。屋子里像多了一个人。', '第二盏亮了。六尾的影子变成了两只。', '第三盏亮了，是歪的那一盏。',
            '第四盏亮了。门口路过的人往里看了一眼。', '第五盏亮了，还差最后一盏。', '六盏都亮了！墙上全是小小的枫叶影子。')
SKY = 'home:sky'  # constellations seen, up to three
LAMP = 'home:lamp'
PUDDING = 'home:pudding'
PRINTS = ('home:print:0', 'home:print:1')
# Presents for something finished: flag -> (who gives it, item).
PRIZES = {SEEDLING: ('花婶', 'lure'), LANTERNS: ('灯笼姐姐', 'ball_crown'), SKY: ('看星星的阿衡', 'ball_dream'),
          PUDDING: ('食堂阿姨', 'snack')}

# Two people doing the same thing within moments of each other.
TOGETHER = {
    'home_pour': '两只杯子轻轻碰了一下。叮。',
    'home_taste': '你们交换了一颗。原来是一样的味道。',
    'home_floss': '两朵云碰在一起，粘成了一朵。',
    'home_ring': '你们一起拉的。这一声，传得特别远。',
    'home_windup': '两个玩具在路上碰见了，互相让了一下。',
    'home_shell': '两个声音叠在一起，听起来像一首歌。',
    'home_soup': '一个往左搅，一个往右搅。汤转了个花。',
    'home_net': '一个按着，一个打结。这一格补得最快。',
    'sprout_view': '你们一人看一只眼，看见的是同一座小镇。',
    'sprout_copy': '两张脸一起贴了上去。这张谁也不许拿走。',
    'sprout_badge': '两张访客证连在一起，没有裁开。',
    'home_bells': '你们同时按了两户，楼上楼下一起喊：「谁呀？」',
}

CARDS = {
    'tea_grandpa': dict(name='茶爷爷', look=(0, 'grandpa'), zone='maple_bridge',
                        line='两个人喝，才叫喝茶。', moments=[('home_gift:home_tea', '在老茶屋里收到一份见面礼。他总在桌上多摆一只杯子。')]),
    'flower_aunt': dict(name='花婶', look=(3, 'green_dress'), zone='maple_bridge',
                        line='你站在旁边陪一会儿，它就长。',
                        moments=[('home_done:'+SEEDLING, '把一棵小苗浇到开花。那朵花的颜色像傍晚。')]),
    'lantern_sister': dict(name='灯笼姐姐', look=(6, 'festival'), zone='maple_bridge',
                           line='小的那盏，照得见回家的那一步。',
                           moments=[('home_done:'+LANTERNS, '点亮了铺子里的六盏灯，墙上全是枫叶影子。')]),
    'star_watcher': dict(name='看星星的阿衡', look=(2, 'wizard'), zone='maple_bridge',
                         line='它不太亮，可是每天都在。',
                         moments=[('home_done:'+SKY, '一起找到了茶壶座、小火车座和两个人座。')]),
    'carpenter_qiao': dict(name='木匠阿桥', look=(1, 'explorer'), zone='shipwreck_bay',
                           line='房子不怕旧，怕没人回来。',
                           moments=[(PRINTS[0], '在新房子的白墙上印了一个手印。'),
                                    (PRINTS[1], '新房子的白墙上，又多了一个手印。')]),
}
