import assert from 'node:assert/strict'
import { createServer } from 'node:http'
import { mkdir, readFile, stat } from 'node:fs/promises'
import { extname, resolve, sep } from 'node:path'
import { chromium } from 'playwright'

const root = resolve(process.argv[2] ?? 'build/web')
const valid = JSON.parse(await readFile(new URL('./fixtures/browser-watch-valid.json', import.meta.url), 'utf8'))
const invalid = { ...valid, sequence: valid.sequence + 1, projection: 'operator' }
const recovered = { ...valid, sequence: valid.sequence + 2 }
const mime = new Map([
  ['.html', 'text/html; charset=utf-8'],
  ['.js', 'text/javascript; charset=utf-8'],
  ['.wasm', 'application/wasm'],
  ['.pck', 'application/octet-stream'],
  ['.png', 'image/png'],
])

let feedRequests = 0
let credentialHeaders = 0
let phase = 'valid'
const states = []
const server = createServer(async (request, response) => {
  const url = new URL(request.url ?? '/', 'http://127.0.0.1')
  if (url.pathname === '/v1/watch/live') {
    feedRequests += 1
    if (request.headers.cookie || request.headers.authorization) credentialHeaders += 1
    const frame = phase === 'invalid' ? invalid : phase === 'recovered' ? recovered : valid
    response.writeHead(200, {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'x-content-type-options': 'nosniff',
    })
    response.end(JSON.stringify(frame))
    return
  }

  const relative = url.pathname === '/' ? 'index.html' : decodeURIComponent(url.pathname.slice(1))
  const file = resolve(root, relative)
  if (file !== root && !file.startsWith(root + sep)) {
    response.writeHead(403).end()
    return
  }
  try {
    const [body, info] = await Promise.all([readFile(file), stat(file)])
    if (!info.isFile()) throw new Error('not a file')
    response.writeHead(200, {
      'content-type': mime.get(extname(file)) ?? 'application/octet-stream',
      'cross-origin-opener-policy': 'same-origin',
      'cross-origin-embedder-policy': 'require-corp',
      'x-content-type-options': 'nosniff',
    })
    response.end(body)
  } catch {
    response.writeHead(404).end('not found')
  }
})

let browser
try {
  await new Promise((resolve, reject) => {
    server.once('error', reject)
    server.listen(0, '127.0.0.1', resolve)
  })
  const { port } = server.address()
  browser = await chromium.launch({
    headless: true,
    args: ['--enable-webgl', '--use-angle=swiftshader', '--enable-unsafe-swiftshader'],
  })
  const page = await browser.newPage({ viewport: { width: 1440, height: 900 } })
  const pageErrors = []
  page.on('pageerror', error => pageErrors.push(error.message))
  page.on('console', message => {
    const text = message.text()
    const prefix = 'NOEMA_WATCH_BROWSER_TEST '
    if (text.startsWith(prefix)) {
      try {
        states.push(JSON.parse(text.slice(prefix.length)))
      } catch (error) {
        pageErrors.push(`invalid WATCH test telemetry: ${error.message}`)
      }
    }
  })
  await page.goto(`http://127.0.0.1:${port}/?noema_test=1`, { waitUntil: 'load', timeout: 90_000 })
  const canvas = page.locator('canvas')
  await canvas.waitFor({ state: 'attached', timeout: 90_000 })
  await page.waitForFunction(() => {
    const canvas = document.querySelector('canvas')
    return canvas && canvas.width >= 640 && canvas.height >= 400
  }, undefined, { timeout: 90_000 })

  const output = resolve('test-results')
  await mkdir(output, { recursive: true })
  const first = await waitForState(states, state => state.visible && state.sequence === valid.sequence, 90_000,
    'exported WATCH did not apply the valid public snapshot')
  assert.deepEqual(first.room_ids, ['frontier-gate', 'market-hall', 'north-landing', 'upper-walk'])
  assert.deepEqual(first.resident_ids, ['resident.wayfinder'])
  assert.equal(first.resident_anchor_count, valid.agents.length, 'resident is instantiated in the Godot district')
  assert.ok(first.geometry_instances > 0, 'valid semantic topology creates actual Godot geometry')
  assert.equal(first.details_empty, false, 'valid projection populates WATCH details')
  const validShot = await page.screenshot({ path: resolve(output, 'watch-valid-snapshot.png') })
  const sceneClip = { x: 380, y: 0, width: 1060, height: 900 }
  const validScene = await page.screenshot({ clip: sceneClip, animations: 'disabled' })

  phase = 'invalid'
  const cleared = await waitForState(states, state => !state.visible && state.sequence === valid.sequence, 90_000,
    'unsupported operator update did not clear the prior semantic projection')
  assert.equal(cleared.details_empty, true, 'unsupported update clears prior details')
  const invalidShot = await page.screenshot({ path: resolve(output, 'watch-invalid-cleared.png') })
  const invalidScene = await page.screenshot({ clip: sceneClip, animations: 'disabled' })

  phase = 'recovered'
  const recovery = await waitForState(states, state => state.visible && state.sequence === recovered.sequence, 90_000,
    'valid public snapshot did not recover after an unsupported update')
  assert.deepEqual(recovery.room_ids, first.room_ids, 'recovery restores the expected connected rooms')
  assert.deepEqual(recovery.resident_ids, first.resident_ids, 'recovery restores the expected resident identity')
  assert.equal(recovery.resident_anchor_count, valid.agents.length, 'recovery reinstantiates resident geometry')
  assert.ok(recovery.geometry_instances > 0, 'recovery reconstructs Godot geometry')
  assert.equal(recovery.details_empty, false, 'recovery restores WATCH details')
  const recoveredShot = await page.screenshot({ path: resolve(output, 'watch-recovered-snapshot.png') })
  const recoveredScene = await page.screenshot({ clip: sceneClip, animations: 'disabled' })

  const browserState = await canvas.evaluate(canvas => ({
    width: canvas.width,
    height: canvas.height,
    webgl2: Boolean(canvas.getContext('webgl2')),
  }))
  assert.ok(browserState.width >= 640 && browserState.height >= 400, 'Web export canvas has usable dimensions')
  assert.ok(browserState.webgl2, 'Godot rendered through WebGL2')
  assert.ok(validShot.length > 1000 && invalidShot.length > 1000 && recoveredShot.length > 1000,
    'all three browser states produce rendered screenshots')
  assert.notDeepEqual(validScene, invalidScene, 'unsupported update changes the rendered world area')
  assert.notDeepEqual(invalidScene, recoveredScene, 'valid recovery changes the rendered world area again')
  assert.deepEqual(recoveredScene, validScene, 'recovery returns the synthetic district to its original render')
  assert.ok(feedRequests >= 3, 'browser fetched valid, unsupported, and recovery frames')
  assert.equal(credentialHeaders, 0, 'public WATCH fetch must omit cookies and authorization')
  assert.deepEqual(pageErrors, [], 'browser page must not raise uncaught JavaScript errors')
  console.log(JSON.stringify({
    status: 'PASS',
    fixture: 'synthetic public WATCH projection; not live-world evidence',
    browser: browser.version(),
    canvas: browserState,
    publicFeedRequests: feedRequests,
    credentialHeaders,
    roomIds: recovery.room_ids,
    residentIds: recovery.resident_ids,
    geometryInstances: recovery.geometry_instances,
    screenshots: {
      valid: validShot.length,
      invalidCleared: invalidShot.length,
      recovered: recoveredShot.length,
    },
  }))
} finally {
  if (browser) await browser.close()
  await new Promise(resolve => server.close(resolve))
}

async function waitForState(history, predicate, timeoutMs, message) {
  const deadline = Date.now() + timeoutMs
  while (Date.now() < deadline) {
    for (let index = history.length - 1; index >= 0; index--) {
      if (predicate(history[index])) return history[index]
    }
    await new Promise(resolve => setTimeout(resolve, 100))
  }
  throw new Error(message)
}
