// Inviting a friend to this room by link or QR code.
import { lanOrigin, code } from './session.js'
import { toast } from './panels.js'

export function share() {
  const link = (lanOrigin || location.origin) + location.pathname + location.search + '#' + code
  if (navigator.clipboard)
    navigator.clipboard
      .writeText(link)
      .then(() => toast('已复制邀请链接'))
      .catch(() => prompt('复制邀请链接', link))
  else prompt('复制邀请链接', link)
}
export function lanInvitation() {
  return (
    '<div class="lan-invite"><img alt="扫码加入本房间" src="/invite/' +
    code +
    '.png"><div><strong>同一 Wi-Fi 扫码加入</strong>' +
    '<span class="lan-host">' +
    new URL(lanOrigin).host +
    '</span></div></div>'
  )
}
