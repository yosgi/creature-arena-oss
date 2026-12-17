// 构建号握手（评审 C1）：服务端在入房回包里带上自己的构建号（build），客户端拿 info.json 里自己的比。
// 不一样说明这页是旧代码（服务端重启后旧页面自动重连，或者 EC2 先于 Pages 部署）：不再处理任何游戏数据，
// 提示后刷新。同一个服务端构建号只直接刷新一次（sessionStorage 记着）；刷新后还对不上（Pages 还没部署好），
// 就显示「更新中，请稍候」，按 15、30、60、120、240 秒退避再刷新。构建号的来源见 build_id.py。
export const KEY = 'prologue.reload.'
export const BACKOFF = [15, 30, 60, 120, 240]

// 纯函数：决定这次握手怎么办。store 是 sessionStorage 那样的 {getItem, setItem}（读写失败当没有）。
// 返回 {action:'ok'} / {action:'reload', text, delay:0} / {action:'wait', text, delay:毫秒}。
export function decide(client, server, store) {
  if (!server || !client || server === client) return { action: 'ok' }
  const key = KEY + server
  let tries = 0
  try {
    tries = Math.max(0, parseInt(store.getItem(key) || '0', 10) || 0)
    store.setItem(key, String(tries + 1))
  } catch {
    // 存储用不了就记不住刷过没有：一律当已经刷过，按退避等一会儿再刷，绝不连环秒刷。
    tries = 1
  }
  if (tries === 0) return { action: 'reload', text: '游戏已更新，正在刷新…', delay: 0 }
  return { action: 'wait', text: '更新中，请稍候', delay: BACKOFF[Math.min(tries - 1, BACKOFF.length - 1)] * 1000 }
}

// 对上了就清掉记数，下次部署又能直接刷新一次。
export function settle(server, store) {
  try { if (server) store?.removeItem(KEY + server) } catch {}
}

// 刷新哪一页：同屏双人（couch.html 里的两个同源 iframe）要刷整页，couch.js 本身也可能是旧的。
export function reloadTarget(win) {
  try { if (win.top && win.top !== win && win.top.location.origin === win.location.origin) return win.top }
  catch {}
  return win
}
