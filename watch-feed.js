// A browser's native fetch follows redirects by default. Pin both the initial
// origin and the transport policy before handing any response back to Godot.
const MAX_BYTES = 4194304
globalThis.NoemaWatch = Object.freeze({
  async read(limit, complete) {
    if (!Number.isSafeInteger(limit) || limit < 0 || limit > MAX_BYTES) {
      complete('')
      return
    }
    const controller = new AbortController()
    const timeout = setTimeout(() => controller.abort(), 10000)
    let frame = ''
    let reader
    let ended = false
    try {
      const local = location.protocol === 'http:' && ['localhost', '127.0.0.1', '[::1]'].includes(location.hostname)
      if (location.protocol !== 'https:' && !local) throw new Error('Untrusted origin')
      const response = await fetch(new URL('/v1/watch/live', location.origin).href, {
        mode: 'same-origin', credentials: 'omit', redirect: 'error',
        cache: 'no-store', signal: controller.signal
      })
      if (response.status !== 200) throw new Error('Unavailable')
      if (!response.body) throw new Error('Unavailable')
      reader = response.body.getReader()
      const decoder = new TextDecoder('utf-8', {fatal:true})
      let size = 0
      let text = ''
      while (true) {
        const {done, value} = await reader.read()
        if (done) {
          ended = true
          break
        }
        size += value.byteLength
        if (size > limit) {
          controller.abort()
          throw new Error('Oversized')
        }
        text += decoder.decode(value, {stream:true})
      }
      frame = text + decoder.decode()
    } catch {
      controller.abort()
    } finally {
      if (reader && !ended) {
        try { await reader.cancel() } catch {}
      }
      clearTimeout(timeout)
    }
    complete(frame)
  }
})
