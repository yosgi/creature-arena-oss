"""服务端和客户端共用的「构建号」：两边不一样时客户端自己刷新（评审 C1）。

为什么要有：协议跟着代码改（比如钓线从列表改成字典），已经开着的旧页面在服务端重启后会自动重连，
继续跑旧的 JS，碰到新格式就卡死。部署顺序又是先 EC2 再 Pages，那段时间里新打开的页面也是旧 JS。
所以服务端在入房回包里带上自己的构建号，客户端拿自己的比，不一样就刷新（见 web/build.js）。

来源（两边按同样的规则取，结果才对得上）：
- 服务端（server_build）：环境变量 PROLOGUE_BUILD_ID → 部署时写下的 <仓库>/.deploy_commit
  （tools/ci/receive_server_deploy.sh 写的提交号）→ 本地开发的兜底。
- Pages 上的客户端（client_build，package_web.py 写进 info.json）：环境变量 ARENA_SOURCE_COMMIT
  （tools/cloudflare/build.sh 给的提交号）→ 兜底。
- 本地开发（server.py 直接发文件和 info.json）：客户端的构建号就是服务端的，永远一致，不会刷新循环。
- 兜底：对外发的网页文件（web/ 下的 js / css / html）内容的哈希。同一份代码两边算出来一样；
  开发时改了文件、服务端没重启，哈希在启动时算好不变，也不会循环。
"""
import hashlib
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PROJECT = ROOT.parents[1]
# 只认提交号这类安全的字符：构建号会原样进 JSON 和 sessionStorage 的键。
SAFE = re.compile(r'^[0-9A-Za-z._-]{1,64}$')


def files_hash(files):
    """files：{网址: 路径}。只算 web/ 下的文本文件，按网址排序，取 sha256 前 16 位，前缀 dev-。"""
    h = hashlib.sha256()
    for url in sorted(files):
        path = Path(files[url])
        if path.parent != ROOT/'web' or path.suffix not in ('.js', '.css', '.html'):
            continue
        h.update(url.encode()+b'\0')
        h.update(path.read_bytes()+b'\0')
    return 'dev-'+h.hexdigest()[:16]


def clean(value):
    value = (value or '').strip()
    return value if SAFE.match(value) and value != 'unknown' else ''


def server_build(files, env=os.environ, project=PROJECT):
    stamped = project/'.deploy_commit'
    deployed = stamped.read_text(encoding='utf-8') if stamped.is_file() else ''
    return clean(env.get('PROLOGUE_BUILD_ID')) or clean(deployed) or files_hash(files)


def client_build(files, env=os.environ):
    return clean(env.get('ARENA_SOURCE_COMMIT')) or files_hash(files)
