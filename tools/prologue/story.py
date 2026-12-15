"""Shared screenplay. Both seats acknowledge each line, including after a reconnect."""
import math

# A position is the point on the path where trainers stand, not the building centre.
PLACES = {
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

STORY = [
    dict(kind='lobby'),
    *lines(('{B}', '你带相机了吧？'),
           ('{A}', '带了。你先把镜头盖还我。')),
    walk('lab', '找林博士领伙伴', '进研究所'),
    *lines(('林博士', '背包放门边吧。挑好伙伴，来我这儿登记。')),
    dict(kind='pick'),
    *lines(('林博士', '顺路给小灯捎点树果。最红的那两颗，在窗台上。')),
    dict(walk('light', '把树果送给小灯', '递树果'), xp=20),
    *lines(('旧灯塔', '小灯吃了一颗，把另一颗搁在椅子上。'),
           ('{B}', '还是给白川叔留的？'),
           ('{A}', '嗯。去年换椅子，它连旧坐垫都搬过来了。')),
    vote('拍合照，镜头往哪边挪一点？', '往左，拍到海。', '往右，把椅子也拍进去。'),
    *lines(('{B}', '{photo}')),
    dict(kind='photo'),
    walk('yard', '和{other}打一场', '开始对决'),
    *lines(('{B}', '输的请吃冰。先说好，我要柠檬的。')),
    dict(kind='duel'),
    *lines(('对战广场', '{result}'),
           ('归航钟', '西岸响了三声短钟。'),
           ('{A}', '有人落水了。走！')),
    walk('bell', '去西岸找船匠阿婆', '问问阿婆'),
    *lines(('船匠阿婆', '礁石后头有个小家伙。天太暗，看不清。'),
           ('{B}', '灯塔能用吗？'),
           ('船匠阿婆', '透镜刚擦完，在我屋里。灯芯还晾在树下。')),
    dict(kind='split', goal='分头取零件', button='取走'),
    *lines(('船匠阿婆', '装好以后，把光往南边打。我去解缆绳。')),
    walk('light', '装好透镜和灯芯', '装上零件'),
    *lines(('{A}', '我先打灯。你看颜色，跟着转。')),
    dict(kind='signal', xp=30),
    *lines(('{B}', '看见了！玛力露，趴在一块木板上。'),
           ('林博士', '超音蝠和鲤鱼王受了惊，堵在码头。我带了帮手来。')),
    dict(kind='recruit'),
    walk('pier', '给救援船开路', '掩护小灯'),
    dict(kind='rescue'),
    *lines(('南码头', '上了岸，玛力露还攥着半截缆绳。'),
           ('船匠阿婆', '这结，怎么多绕了两圈……'),
           ('{A}', '白川叔教过我。留个小环，小灯用爪子就能拉开。'),
           ('{B}', '可他的船十年前就没回来了。'),
           ('船匠阿婆', '我知道。这是新绳。')),
    walk('light', '送小灯回去', '坐一会儿'),
    *lines(('旧灯塔', '小灯把椅子往屋檐下推了推。树果没淋到雨。'),
           ('{B}', '照片洗好了。背面留了块地方，写点什么？')),
    vote('在合照背面写一行字。', '下个港口，去问问这根绳子。', '回来的时候，再拍一张。'),
    *lines(('第二天清晨', '小灯一路跟到山脚。')),
    walk('hill', '沿北山小路出发', '出发'),
    *lines(('{A}', '对了，昨天的冰……'),
           ('{B}', '记着呢。下个镇就有。')),
    dict(kind='end'),
]

# Anchor scenery to events, so editing a dialogue doesn't change when the light comes on.
def stage(kind):
    return next(i for i, scene in enumerate(STORY) if scene['kind'] == kind)

def arrival(place):
    return next(i + 1 for i, scene in enumerate(STORY) if scene.get('place') == place)

def setting(index):
    return dict(storm=stage('duel') < index <= stage('rescue'),
                dusk=stage('rescue') < index <= max(i for i,s in enumerate(STORY) if s['kind']=='vote'),
                berry=index >= arrival('light'), lit=index > stage('signal'),
                atPier=stage('rescue') <= index < next(i+1 for i,s in enumerate(STORY)
                    if s.get('place')=='light' and i>stage('rescue')),
                marill=index > stage('signal'), granny=stage('duel') < index <= stage('split'),
                departure=index > stage('rescue') and index >= stage('end')-3)

SETTINGS = [setting(i) for i in range(len(STORY))]
