import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'
const script = readFileSync(new URL('../watch-feed.js', import.meta.url), 'utf8')
async function request(origin, response, limit = 8) {
  let sent = false
  let result
  const context = {
    location: new URL(origin),
    URL, AbortController, setTimeout, clearTimeout, TextDecoder,
    fetch: async (url, options) => {
      sent = true
      assert.equal(url, 'https://example.org/v1/watch/live')
      assert.equal(options.mode, 'same-origin')
      assert.equal(options.credentials, 'omit')
      assert.equal(options.redirect, 'error')
      assert.equal(options.cache, 'no-store')
      return response
    }
  }
  runInNewContext(script, context)
  await context.NoemaWatch.read(limit, data => { result = data })
  return {sent, result}
}
const page = 'https://example.org/watch/?feed=elsewhere'
assert.deepEqual(await request(page, new Response('ok')), {sent:true, result:'ok'})
assert.deepEqual(await request('http://example.org', new Response('ok')), {sent:false, result:''})
assert.deepEqual(await request('file:///tmp/index.html', new Response('ok')), {sent:false, result:''})
assert.equal((await request(page, new Response('✦✦✦'))).result, '')
assert.equal((await request(page, new Response('bad', {status:403}))).result, '')
assert.equal((await request(page, new Response(new Uint8Array([255])))).result, '')
assert.equal((await request(page, new Response('ok'), 4 * 1024 * 1024 + 1)).result, '')

let overflowReads = 0
let overflowCanceled = false
const overflow = {
  status: 200,
  body: {getReader: () => ({
    read: async () => {
      overflowReads += 1
      if (overflowReads === 1) return {done:false, value:new Uint8Array([111,107])}
      if (overflowReads === 2) return {done:false, value:new Uint8Array([33,33,33])}
      throw new Error('reader continued after overflow')
    },
    cancel: async () => { overflowCanceled = true }
  })}
}
assert.deepEqual(await request(page, overflow, 4), {sent:true, result:''})
assert.equal(overflowReads, 2)
assert.equal(overflowCanceled, true)

let malformedCanceled = false
const malformed = {
  status: 200,
  body: {getReader: () => ({
    read: async () => ({done:false, value:new Uint8Array([255])}),
    cancel: async () => { malformedCanceled = true }
  })}
}
assert.equal((await request(page, malformed)).result, '')
assert.equal(malformedCanceled, true)

let timeoutAction
let timeoutDelay
let timedOutSignal
let clearedTimer
let timeoutResult
const timeoutContext = {
  location: new URL(page), URL, AbortController, TextDecoder,
  setTimeout: (callback, delay) => {
    timeoutAction = callback
    timeoutDelay = delay
    return 17
  },
  clearTimeout: id => { clearedTimer = id },
  fetch: async (_url, options) => {
    timedOutSignal = options.signal
    timeoutAction()
    assert.equal(options.signal.aborted, true)
    throw new Error('request timed out')
  }
}
runInNewContext(script, timeoutContext)
await timeoutContext.NoemaWatch.read(1024, data => { timeoutResult = data })
assert.equal(timeoutDelay, 10000)
assert.equal(timedOutSignal.aborted, true)
assert.equal(clearedTimer, 17)
assert.equal(timeoutResult, '')
console.log('Public browser adapter checks passed')
