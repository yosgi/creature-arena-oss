// One WebSocket owns the seat. A local data channel may carry the same
// commands and snapshots without changing origin, room or credentials.
export function roomRoute(socket, receive, changed) {
  let pc, channel, deadline, heartbeat, lastPong
  let last = 0, seq = 0, status = 'checking'
  const pending = new Map()
  function setStatus(next) {
    status = next
    changed()
  }
  function stop() {
    clearTimeout(deadline)
    clearInterval(heartbeat)
    const peer = pc
    pc = channel = null
    peer?.close()
  }
  function fallback() {
    if (status === 'online' || status === 'closed') return
    stop()
    setStatus('online')
    if (socket.readyState === WebSocket.OPEN) {
      socket.send('{"direct":"off"}')
      for (const command of pending.values()) socket.send(command)
    }
  }
  function sendLocal(packet) {
    if (channel?.readyState !== 'open' || channel.bufferedAmount > 32768) return fallback()
    try {
      channel.send(packet)
    } catch {
      fallback()
    }
  }
  async function start() {
    try {
      const peer = (pc = new RTCPeerConnection({ iceServers: [] }))
      const pipe = (channel = peer.createDataChannel('town', { ordered: true }))
      deadline = setTimeout(fallback, 8500)
      peer.onconnectionstatechange = () => {
        if (pc === peer && ['failed', 'closed'].includes(peer.connectionState)) fallback()
      }
      pipe.onclose = pipe.onerror = () => {
        if (pipe === channel) fallback()
      }
      pipe.onmessage = (event) => {
        if (pipe !== channel) return
        const msg = JSON.parse(event.data)
        // Field snapshots keep arriving even when the client's uplink is lost.
        // Only a round trip proves we can still deliver player input.
        if (msg.direct === 'pong') {
          lastPong = performance.now()
          return
        }
        if (status === 'checking') {
          lastPong = performance.now()
          clearTimeout(deadline)
          setStatus('local')
          heartbeat = setInterval(() => {
            if (performance.now() - lastPong > 2200) return fallback()
            sendLocal('{"direct":"ping"}')
          }, 700)
          // Re-send input still in flight on the slower connection in order.
          for (const [id, command] of pending) if (id > msg.ack) sendLocal(command)
        }
        receive(msg)
      }
      const offer = await peer.createOffer()
      await peer.setLocalDescription(offer)
      if (pc === peer && socket.readyState === WebSocket.OPEN)
        socket.send(JSON.stringify({ offer: offer.sdp }))
    } catch {
      if (status === 'checking') fallback()
    }
  }
  return {
    start,
    get status() {
      return status
    },
    accept(msg) {
      if (msg.answer) {
        if (pc) pc.setRemoteDescription({ type: 'answer', sdp: msg.answer }).catch(fallback)
        return false
      }
      if (!msg.serial) return true
      if (msg.serial <= last) return false
      last = msg.serial
      for (const id of pending.keys()) if (id <= msg.ack) pending.delete(id)
      return true
    },
    send(command) {
      const packet = JSON.stringify({ ...command, seq: ++seq })
      if (status === 'checking' || status === 'local') pending.set(seq, packet)
      if (pending.size > 32) return fallback()
      if (status === 'local') sendLocal(packet)
      else socket.send(packet)
    },
    close() {
      status = 'closed'
      pending.clear()
      stop()
    },
  }
}
