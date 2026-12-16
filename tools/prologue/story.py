"""Shared screenplay. Both seats acknowledge each line, including after a reconnect."""
import math
from roster import PARTNERS

# A position is the point on the path where trainers stand, not the building centre.
PLACES = {
    'camp': [461,136,'归巢会帐篷'], 'grove': [307, 132, '枫树林'], 'elm': [674,255,'老枫树'],
    'orchard': [390,181,'果园小径'], 'house': [184,152,'柿子巷七号'],
    'lastTrain': [528,306,'一号站台'], 'gate': [392,72,'车站北口'],
    'ice': [184, 152, '柠檬冰摊'], 'depot': [608, 152, '枫桥站'],
    'bench': [102, 307, '站台长椅'], 'switch': [266, 306, '道岔台'],
    'ring': [390, 247, '枫桥道馆'], 'platform': [528, 306, '一号站台'],
    'lab': [184, 152, '海风研究所'], 'light': [608, 152, '旧灯塔'],
    'yard': [390, 247, '对战广场'], 'pier': [528, 396, '南码头'],
    'bell': [102, 307, '归航钟'], 'hill': [392, 70, '北山小路'],
    'shed': [266, 306, '船匠的小屋'], 'tree': [674, 255, '风铃树'],
}
BLOCKS = [[135,66,233,134],[565,39,650,131],[223,236,307,289],[646,181,701,235],[83,248,120,293]]
def land(x,y):
    return ((55 <= x <= 714 and 64 <= y <= 324) or
            (507 <= x <= 550 and 318 <= y <= 403)) and not any(a<=x<=c and b<=y<=d for a,b,c,d in BLOCKS)

def path(pos, dest):
    """8px waypoints with no cutting through blocked corners."""
    import heapq
    dx,dy=dest
    def h(x,y): return math.hypot(x-dx,y-dy)
    origin=tuple(pos)
    open_set=[(0,0,origin)]
    cost={origin:0}
    parent={}
    while open_set:
        _,g,p=heapq.heappop(open_set)
        if cost[p]!=g: continue
        x,y=p
        if h(x,y)<9 and land(x,dy) and land(dx,y):
            out=[dest]
            while p!=origin:
                out.append(list(p))
                p=parent[p]
            return out[::-1]
        for i,j in ((8,0),(-8,0),(0,8),(0,-8),(8,8),(-8,8),(8,-8),(-8,-8)):
            q=(x+i,y+j)
            if not land(*q) or not land(x+i,y) or not land(x,y+j): continue
            ng=g+math.hypot(i,j)
            if ng<cost.get(q,1e9):
                cost[q]=ng
                parent[q]=p
                heapq.heappush(open_set,(ng+h(*q),ng,q))
    return []

def walk(place, goal, action):
    return dict(kind='walk',place=place,goal=goal,button=action)

def lines(*text):
    return [dict(kind='talk',who=a,text=b) for a,b in text]

def vote(q,a,b):
    return dict(kind='vote',text=q,options=[a,b])

TICKET_NOTES = ['输了明天还跟你搭档！','赢了就跟我再打一场！']

# A and B are the two seats. W and L follow the duel result only where it matters.
STORY = [
    dict(kind='lobby'),
    *lines(('{B}', '咦，{A}！你起来啦？我正要去敲你家窗户呢！'),
           ('{A}', '你五点就敲过一次了……走吧，研究所该开门了。')),
    walk('lab', '去找林博士', '进研究所'),
    *lines(('林博士', '来得真早啊！明天去挑战枫桥道馆，想好带谁去了吗？')),
    dict(kind='pick'),
    *lines(('林博士', '对了，小灯还在灯塔等你们去拍照呢。帮我把这两颗树果捎给它吧。')),
    walk('light', '去灯塔找小灯', '递给小灯'),
    *lines(('{B}', '小灯！快看，今天有两颗哦！'),
           ('旧灯塔', '年迈的电龙吃了一颗树果，把另一颗放在门口的椅子上。'),
           ('{B}', '又在看海。每到傍晚都这样。'),
           ('{A}', '听阿婆说，以前救援队一出海，小灯总是第一个跳上船。'),
           ('{B}', '它的训练家出海都十年了。小灯还给他留着啊。'),
           ('{A}', '小灯，来拍照啦！你站中间！')),
    vote('相机往哪边挪一点？', '往左，拍到海。', '往右，拍到椅子。'),
    *lines(('{A}', '{photo}'),
           ('{B}', '{pose}')),
    *lines(('{B}', '哎，照片得等一会儿才显出来。那咱们……'),
           ('{A}', '{challenge}')),
    walk('yard', '和{other}去广场对战', '准备对战'),
    *lines(('{B}', '输的人请吃冰！我要柠檬味的！')),
    dict(kind='duel'),
    dict(kind='result', battle='duel'),
    *lines(('{B}', '{result}')),
    dict(kind='photo'),
    dict(kind='talk', who='归航钟', text='当！当！当！', cue='alarm'),
    *lines(('{A}', '三下！有人落水了！')),
    walk('bell', '去归航钟那边看看', '问问阿婆'),
    *lines(('船匠阿婆', '你们看得见吗？南边那块礁石旁边，有只宝可梦！'),
           ('{B}', '雨太大了……阿婆，能让小灯往那边照照吗？'),
           ('船匠阿婆', '哎哟，偏偏赶上今天洗灯！透镜还在我屋里，灯片晾在风铃树下呢。')),
    dict(kind='split', goal='分头去拿', button='拿上'),
    *lines(('船匠阿婆', '我去开船！灯塔那边拜托你们了！')),
    walk('light', '回灯塔找小灯', '装好透镜和灯片'),
    *lines(('旧灯塔', '小灯把尾巴伸到透镜后面。'),
           ('{A}', '看这边！我打什么颜色的灯，你就转到什么颜色。然后换你！')),
    dict(kind='signal'),
    *lines(('{B}', '看见了！是玛力露！它趴在一块木板上！'),
           ('{A}', '糟了，鲤鱼王一直在撞船！'),
           ('{B}', '上面还有超音蝠！走，咱们去把它们引开！')),
    walk('pier', '去码头帮阿婆', '引开它们'),
    dict(kind='rescue'),
    dict(kind='result', battle='rescue'),
    *lines(('南码头', '船靠了岸。阿婆的雨衣里，钻出一对蓝耳朵。'),
           ('船匠阿婆', '来，帮我抱一下。哎，小灯！跑慢点儿！')),
    walk('light', '抱玛力露去避雨', '进灯塔'),
    *lines(('旧灯塔', '小灯把玛力露抱上椅子，递给它那颗树果。'),
           ('{A}', '咦，那颗树果……'),
           ('船匠阿婆', '以前救援队的队长头一回把小灯抱回来，也是让它坐这儿。'),
           ('{B}', '小灯也掉进过海里？'),
           ('船匠阿婆', '嗯。那时候它还是只咩利羊呢。'),
           ('船匠阿婆', '队长蹲在这儿给它擦毛。它倒好，抱着颗树果，吃得可香了。')),
    dict(kind='talk', who='旧灯塔', text='玛力露把树果掰成两半，举起一半，递到小灯嘴边。', cue='share'),
    *lines(('{A}', '小灯，咱们说好了。谁先成为冠军，谁就回来接你。'),
           ('{B}', '那要是我们两个都成不了冠军呢？'),
           ('{A}', '那就一起回来呗。')),
    *lines(('{B}', '{retake}')),
    vote('在照片背面写点什么？', '今天，椅子借玛力露坐啦！', '小灯，下次还给你带两颗。'),
    dict(kind='talk', who='第二天早上', text='雨停了。小灯一手拎着一个背包，已经在山脚下等了。', cue='morning'),
    walk('hill', '翻过北山，去枫桥道馆', '跟小灯道别'),
    *lines(('{A}', '小灯，我们走啦！'),
           ('{B}', '等一下！小灯，背包！')),
    dict(kind='postcard'),
]

# The first chapter uses the same walkable footprint as the harbour above the shoreline.
CHAPTER_ONE = len(STORY)
STORY += [
    dict(kind='talk',who='第一章　第一次离开家',text='翻过北山，枫树林里传来了轻轻的敲击声。'),
    walk('grove','去林子里听听','拨开树枝'),
    *lines(('小满','嘘！别踩着它的脚印！'),
           ('{B}','脚印绕着树转了一圈……又一圈？'),
           ('小满','这只咩利羊迷路啦。我叫小满。能帮我把它领到前面的帐篷去吗？')),
    walk('camp','带咩利羊回帐篷','掀开帐篷'),
    *lines(('归巢会的姐姐','找到你啦！腿上的绷带怎么又蹭掉了？'),
           ('小满','归巢会专门照顾受伤的宝可梦。咦？你们听！')),
    dict(kind='talk',who='归巢会的姐姐',text='是窝里那颗蛋！一人托住一边，轻点儿……',cue='shell'),
    dict(kind='talk',who='枫树林',text='咔嚓。小小的脑袋顶着半片蛋壳，钻了出来。',cue='hatch'),
    *lines(('{B}','哇，我还是头一回接住刚孵出来的宝可梦！'),
           ('小满','快看，别的蛋都出来玩了。你呢？'),
           ('{A}','你这颗也要孵了？'),
           ('小满','我每到一个新地方就问它一遍。等我走遍所有地区，它总会答我一声吧。')),
    dict(kind='talk',who='小满',text='我去给它看看山那边的湖。下次见！',cue='trail'),
    *lines(('{B}', '{ice}')),
    walk('ice', '去买柠檬冰', '买冰'),
    *lines(('柠檬冰摊', '{lemon}'),
           ('{W}', '老板，能借我支笔吗？'),
           ('{L}', '你在杯底画个圈干什么？'),
           ('{W}', '我猜枫桥徽章有这么大。待会儿拿到手就知道了！')),
    walk('depot', '打听道馆在哪儿', '问问站长'),
    *lines(('{L}', '请问，去枫桥道馆怎么走？'),
           ('站长阿枫', '往后退两步。好，抬头！'),
           ('候车室', '站长把「售票处」的牌子翻了个面。上面写着「枫桥道馆」。'),
           ('站长阿枫', '欢迎！我是馆主阿枫。两位要搭档挑战的话，名字就写在同一行。'),
           ('{L}', '我写好啦。给。'),
           ('{W}', '……哎，纸戳破了。咱们去那边坐会儿吧。')),
    walk('bench', '去站台的长椅那儿', '坐下'),
    *lines(('{L}', '喂，你掉东西了。'),
           ('站台长椅', '是张回潮汐镇的车票。发车时间是傍晚六点十分。'),
           ('{L}', '你要回去？'),
           ('{W}', '刚才登记的时候，你看见咱们上面那一行了吗？'),
           ('{W}', '有个名字被划掉了。旁边又写了个新的。'),
           ('{W}', '要是我害你输了……下次你会换个人搭档吗？'),
           ('{L}', '你这票什么时候买的？'),
           ('{W}', '在山口。你蹲下来系鞋带的时候。'),
           ('{L}', '我说呢。难怪你是2号。'),
           ('站台长椅', '{L}从口袋里掏出一张同一班车的票。1号。'),
           ('{W}', '你也买了？！'),
           ('{L}', '嗯。我连回去怎么跟博士说都想好了。')),
    dict(kind='ticket',text='在车票背面给{other}留句话吧。',options=TICKET_NOTES),
    dict(kind='talk',who='{L}',text='{reply}',cue='exchange'),
    *lines(('{W}', '走吧。我还没签名呢！')),
    walk('switch', '去道岔台找阿枫', '补上名字'),
    *lines(('{L}', '阿枫，上面那一组怎么换人了？'),
           ('站长阿枫', '换人？哦，那孩子把自己宝可梦的名字填上去了。'),
           ('站长阿枫', '我一喊「可达鸭」，它还真摇摇摆摆地过来报到了。'),
           ('站长阿枫', '好，两位！一人管半边铁轨，想办法让小车开到对面吧！')),
    dict(kind='rails'),
    *lines(('站长阿枫', '绿灯亮了！卡蒂狗、咩利羊，该你们上场了！'),
           ('{B}', '咦？那不是刚才在铁轨旁边巡逻的卡蒂狗吗？'),
           ('站长阿枫', '对呀。还有那盏绿灯，你猜是谁点亮的？')),
    walk('ring', '和{other}一起挑战阿枫', '挑战道馆'),
    dict(kind='gym'),
    dict(kind='result',battle='gym'),
    *lines(('站长阿枫', '真有你们的！来，枫桥徽章，一人一枚！'),
           ('{L}', '拿杯子来，比比看！'),
           ('{W}', '……差一点点。笔呢？'),
           ('{L}', '不许改！')),
    dict(kind='talk',who='站台广播',text='开往潮汐镇的末班车就要发车了。请乘客们抓紧时间上车。',cue='depart'),
    walk('platform', '去一号站台', '看看列车'),
    *lines(('{B}', '刚才一听见广播，我差点就上车了。'),
           ('{A}', '你想回家啦？'),
           ('{B}', '我想赶紧跑去敲你家窗户，给你看看我的徽章！'),
           ('{B}', '……忘了你就在旁边。'),
           ('{A}', '那你敲吧。')),
    dict(kind='talk',who='傍晚六点十分',text='{B}在空杯子上敲了两下。列车开走了。',cue='knock'),
    *lines(('{A}', '谁呀？这才早上五点……'),
           ('{B}', '是我啦！快开窗！你看我拿到什么了！')),
    dict(kind='tickets'),
]

# The same station a day later. A different player carries each clue.
CHAPTER_TWO = len(STORY)
STORY += [
    dict(kind='talk',who='第二章　被遗弃的伙伴',text='第二天，枫桥站。早班车进站了。',cue='arrival'),
    *lines(('{B}', '哎！当心脚下！'),
           ('一号站台', '一只{pet}从两人中间钻过去，沿着车厢一路小跑。'),
           ('{A}', '第一扇门，第二扇门……它每扇门都要看一遍啊。')),
    dict(kind='talk',who='站长阿枫',text='栗子！车上没人啦。来，吃早饭。',cue='empty'),
    *lines(('{B}', '它在接谁？'),
           ('站长阿枫', '一个叫阿禾的姑娘。三年前从这儿坐车走的。'),
           ('站长阿枫', '有人说她不要栗子了。可我刚来那会儿，还见过她寄来的信。'),
           ('{A}', '信还在吗？'),
           ('站长阿枫', '去问问送信的那对姐弟吧。今天轮到他俩带新人跑邮路。')),
    walk('ring','去找邮差姐弟','打个招呼'),
    *lines(('邮差小路','来得正好，麻烦你们陪这两个小家伙练一场吧！'),
           ('邮差小路','昨天它们在路上碰到别的训练家，紧张得连信包都落下了。')),
    dict(kind='post'),
    dict(kind='result',battle='post'),
    *lines(('邮差小路','{practice}'),
           ('邮差小路','阿禾啊……我记得她每次寄信，信封上都画着一粒栗子。'),
           ('邮差小路','长椅底下有个旧报箱。没准儿还留着信封。'),
           ('{B}','那我去问问售票处的人。咱们一会儿在树下碰头！')),
    dict(kind='search',button='打听'),
    dict(kind='inspect'),
    dict(kind='evidence'),
    walk('elm','去树下碰头','交换线索'),
    *lines(('{A}','{clueA}'),('{B}','{clueB}'),
           ('{A}','原来是柿子巷七号。走，去问问。')),
    walk('orchard','穿过果园','看看草丛'),
    *lines(('果园','一只可达鸭抱着头冲了出来。一旁的菊草叶也摆好了架势。'),
           ('{B}','等等，咱们只是借个道……哇！')),
    dict(kind='orchardBattle'),
    dict(kind='result',battle='orchardBattle'),
    *lines(('{A}','{orchard}'),
           ('{B}','对不起啊。来，帮我把这几个也埋回去。')),
    walk('house','找柿子巷七号','敲门'),
    *lines(('阿禾的妈妈','栗子？好久没人来家里叫这个名字了。'),
           ('{B}','阿姨，能请阿禾去一趟车站吗？它每天都去接她。'),
           ('阿禾的妈妈','……你们先坐。我去拿样东西。'),
           ('柿子巷七号','她捧来一个饼干盒。里面全是画着小栗子的信封。'),
           ('阿禾的妈妈','阿禾去城里看病。走的时候，医生说住上两个礼拜就能回来了。'),
           ('阿禾的妈妈','那年冬天，她病得太重，没能回来。'),
           ('{B}','……对不起。'),
           ('阿禾的妈妈','没事。你们肯来，我很高兴。'),
           ('阿禾的妈妈','这些都是她写给车站的。最后这封，她写到一半就没力气了。后面是我替她写的。')),
    dict(kind='letter',who='阿禾',text='站长先生，\n天冷了，麻烦您把栗子的窝挪到售票窗底下。那里下午晒得到太阳。\n\n还有一件事。\n如果有一天它愿意跟别人走了，请不要告诉它，我还在等它。'),
    *lines(('阿禾的妈妈','它以前送她上学，也要送到车门口。'),
           ('阿禾的妈妈','阿禾在窗上敲两下，它就肯回家了。')),
    walk('lastTrain','回去陪栗子','坐在栗子旁边'),
    dict(kind='talk',who='站台广播',text='开往潮汐镇的末班车就要发车了。',cue='lastCall'),
    *lines(('{B}','要不要……敲两下？'),
           ('{A}','今天咱们陪它等完吧。')),
    dict(kind='talk',who='一号站台',text='车开走了。栗子往旁边挪了挪，把下巴搁在了{starter}背上。',cue='lastGone'),
    *lines(('{B}','小灯每天在塔上，看到最后一艘船回来，也是这样的吗？'),
           ('{A}','我不知道。以前天一黑，咱俩就被喊回家吃饭了。'),
           ('{B}','下次带饭去。')),
    dict(kind='talk',who='第三天早上',text='阿枫把两份热饭团塞进了背包。',cue='daybreak'),
    walk('gate','从北口出发','回头看看'),
    *lines(('{A}','你有没有听见……'),
           ('北口','两人一停，背后的脚步声也停了。'),
           ('{B}','栗子？你都走到这儿啦！'),
           ('站长阿枫','它头一回走这么远。愿意跟你们走就带上吧。我家院子也还有地方。')),
    dict(kind='homeChoice',text='栗子挨着你坐了下来。',options=['拍拍背包，邀它一起走。','陪它去看看阿枫家的院子。']),
    *lines(('北口','{decision}'),('{B}','{goodbye}')),
    dict(kind='end'),
]

# Each trainer receives just one of these prompts, even over a reconnect.
SEARCH = (
    ('bench','看看长椅下的报箱','旧报箱里有两样东西。',(
        ('翻看旧信封','一粒小栗子，画在邮票旁边。寄件地址只剩下了「柿子巷」。'),
        ('翻看退信簿','有一行是阿禾的名字！地址写着柿子巷，门牌号被水泡掉了。'))),
    ('depot','去售票处打听','售票员还记得阿禾。',(
        ('问她住在哪儿','「门牌号？七号呀。每年秋天，她家门口的柿子都得分半棵树给街坊。」'),
        ('问栗子的名字','栗子小时候老去咬门牌。售票员说，七号那个七，缺了一角。'))),
)


# The rival tries to get the first trainer's partner to look at the camera.
PHOTO_LINES = {
    'charmander': '小火龙，尾巴往这边一点……烫烫烫！',
    'squirtle': '杰尼龟，别缩进去啊！拍完再躲！',
    'bulbasaur': '妙蛙种子，藤鞭借我用一下！够得着快门吗？',
    'cyndaquil': '火球鼠，睁开眼睛……咦，已经睁开啦？',
    'totodile': '小锯鳄，松口！那是相机带子！',
    'chikorita': '菊草叶，叶子往旁边歪一点。对，露出脸来！',
    'torchic': '火稚鸡，别追着我跑呀！好好，我不动了。',
    'mudkip': '水跃鱼，等一下！拍完了再去游泳！',
    'treecko': '木守宫，你爬那么高就拍不到你啦！',
    'pichu': '皮丘，你一笑我头发就竖起来了！',
    'eevee': '伊布，看这边！我手上有……哎呀，你还真信啊！',
    'dratini': '迷你龙，松一点，松一点……我还得喘气呢！',
    'ralts': '拉鲁拉丝，别躲啦。站我旁边好不好？',
    'gastly': '鬼斯，别穿过去！站在相机前面就行！',
    'growlithe': '卡蒂狗，坐下！……咦，你怎么坐我脚上了？',
    'psyduck': '可达鸭，看这里！这边！……算了，就这样吧。',
    'mareep': '咩利羊，别蹭了！我头发都跟你一样蓬了！',
    'larvitar': '幼基拉斯，嘴里那块石头先放一放嘛！',
}


def dialogue(scene, players, winner, votes, tickets, preview, pet, clues, keeper, results):
    """Resolve shared dialogue once, keeping names and portraits on the same seat."""
    a,b = players
    first = 0 if winner == 0 else 1
    w,l = players[first],players[1-first]
    roles = {'{A}':a, '{B}':b, '{W}':w, '{L}':l}
    line = scene['text']
    if line == '{practice}':
        line = {'A':'输啦。哎，今天两个信包都还在！有进步！',
                'B':'好啦好啦，赢了也别跳！信又要撒出来了！'}.get(results.get('post'),'打了个平手！两个信包都还在，真不错。')
    elif line == '{orchard}':
        line = {'A':'它们一直往草丛里看……啊！咱们踩着人家藏的树果了！',
                'B':'好啦，我认输！我往后退……咦，脚底下是它们藏的树果？'}.get(results.get('orchardBattle'),'等一下！咱们脚底下这堆树果，是它们藏的吧？')
    elif line == '{decision}':
        line = ('栗子踩进阿枫家的院子，绕着有太阳的窗台转了两圈。' if keeper is None else
                players[keeper]['name']+'蹲下来。栗子钻进了背包，把两个饭团都挤了出来。')
    elif line == '{goodbye}':
        line = ('阿枫，咱们下次来，能去你家看栗子吗？' if keeper is None else
                '哎，那是我的早饭！……你吃哪个？')
    elif line in ('{clueA}', '{clueB}'):
        seat = int(line == '{clueB}')
        line = (('信封上写着柿子巷。门牌号那一角破了。','我查了退信簿，阿禾住在柿子巷。你那边呢？'),
                ('七号！听说她家门口有一棵大柿子树。','七号！栗子还把那个七给咬缺了一角。'))[seat][clues[seat]]
    elif line == '{photo}':
        line = ('好，这边能拍到海！' if votes == [0,0] else
                '椅子也拍进去吧。小灯，再往我这边挪一点。' if votes == [1,1] else
                '我退两步试试……行，海和椅子都拍得下！')
    elif line == '{pose}':
        mon = PARTNERS[a['partner']]
        line = (f'我一喊{mon["name"]}，怎么两只都跑过来了！'
                if a['partner'] == b['partner'] else PHOTO_LINES[mon['id']])
    elif line == '{challenge}':
        mon = PARTNERS[b['partner']]['name']
        line = (f'去广场吧！让两只{mon}比一比！' if a['partner'] == b['partner'] else
                f'去广场，对吧？我早就想跟你的{mon}打一场了！')
    elif line == '{result}':
        line = ('平手啊……那一人出一半？' if winner < 0 else
                '唔……好吧。你想吃什么味的？' if winner == 0 else
                '我赢啦！那个，冰能不能要双份的？')
    elif line == '{retake}':
        line = ('快拿相机！这回可得把椅子拍进去！' if votes == [0,0] else
                '相机呢？快，趁玛力露还坐在椅子上，再拍一张！')
    elif line == '{ice}':
        line = ('闻到了吗？柠檬冰！走，咱们合买一杯！' if winner < 0 else
                '那儿有卖冰的！昨天说好我请，走吧！' if winner == 0 else
                '快看，柠檬冰！昨天说的双份还算数吧？')
    elif line == '{lemon}':
        line = ('两个人凑了凑零钱，买了一大杯柠檬冰。' if winner < 0 else
                '{L}买了杯双份柠檬冰，递给了{W}。')
    elif line == '{reply}':
        if len(tickets)==2 and tickets[0]==tickets[1]:
            line = '你也写的这个？你偷看了吧！'
        elif len(tickets)==2 and tickets[first] == TICKET_NOTES[0]:
            line = '好啊。就算明天还输，后天我也来！'
        else:
            line = '行！赢了阿枫就跟你比一场！'
    elif scene.get('cue') == 'knock' and preview:
        # A chapter-only start skips the early morning visit.
        line = '{B}学着每天早上敲窗的样子，在杯子上敲了两下。列车开走了。'
    scene['text'] = line.format(A=a['name'], B=b['name'], W=w['name'], L=l['name'],
                                pet=PARTNERS[pet]['name'],starter=PARTNERS[a['partner']]['name'])
    role = roles.get(scene['who'])
    if role is not None:
        scene.update(who=role['name'],speaker=role['look'])
    else:
        scene['speaker'] = {'林博士':8,'船匠阿婆':9,'站长阿枫':10,
                            '小满':11,'归巢会的姐姐':12,'阿禾的妈妈':13,'邮差小路':12}.get(scene['who'])


# Anchor scenery to events, so editing a dialogue doesn't change when the light comes on.
def stage(kind):
    return next(i for i, scene in enumerate(STORY) if scene['kind'] == kind)

def arrival(place):
    return next(i + 1 for i, scene in enumerate(STORY) if scene.get('place') == place)

CUES = {scene['cue']: i for i,scene in enumerate(STORY) if 'cue' in scene}

def setting(index):
    if index >= CHAPTER_TWO:
        return dict(maple=True, stationStory=True, green=True,
                    train=index<CUES['empty'] or CUES['lastCall']<=index<CUES['lastGone'],
                    gone=CUES['empty']<=index<stage('post') or CUES['lastGone']<=index<CUES['daybreak'],
                    dusk=CUES['lastCall']<=index<CUES['daybreak'],
                    postRun=CHAPTER_TWO<=index<stage('search'), visiting=arrival('house')<=index,
                    orchard=arrival('elm')<=index<arrival('lastTrain')-1,
                    waiting=index<stage('post') or arrival('lastTrain')-1<=index<CUES['daybreak'],
                    following=index>=CUES['daybreak'], resting=CUES['lastGone']<=index<CUES['daybreak'])
    if index >= CHAPTER_ONE:
        return dict(maple=True, forest=index<CUES['trail'], camp=index>=arrival('camp'), hatching=CUES['shell']<=index<CUES['hatch'],
                    hatched=CUES['hatch']<=index<CUES['trail'], atSwitch=index>=arrival('switch'), atRing=index>=stage('gym')-1, dusk=index>=CUES['depart'], green=index>stage('rails'),
                    train=CUES['depart'] <= index < CUES['knock'], gone=index>=CUES['knock'])
    rescue = stage('rescue')
    shelter = next(i+1 for i,s in enumerate(STORY) if s.get('place')=='light' and i>rescue)
    morning = CUES['morning']
    return dict(storm=CUES['alarm'] <= index <= rescue, dusk=rescue < index < morning,
                berry=arrival('light') <= index < shelter, lit=stage('signal') < index < morning,
                atPier=rescue <= index < shelter, sheltered=shelter <= index < morning,
                shared=CUES['share'] <= index < morning, marill=stage('signal') < index < morning,
                granny=CUES['alarm'] <= index <= stage('split'), departure=index >= morning)

SETTINGS = [setting(i) for i in range(len(STORY))]
