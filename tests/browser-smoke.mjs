import assert from 'node:assert/strict'
import { createServer } from 'node:http'
import { mkdir, readFile, stat } from 'node:fs/promises'
import { extname, resolve, sep } from 'node:path'
import { chromium } from 'playwright'

const root = resolve(process.argv[2] ?? 'build/web')
const fixture = await readFile(new URL('./fixtures/browser-watch-valid.json', import.meta.url))
const mime = new Map([
  ['.html', 'text/html; charset=utf-8'],
  ['.js', 'text/javascript; charset=utf-8'],
  ['.wasm', 'application/wasm'],
  ['.pck', 'application/octet-stream'],
  ['.png', 'image/png'],
])

let feedRequests = 0
let credentialHeaders = 0
let releaseFirstFeed
const firstFeed = new Promise(resolve => { releaseFirstFeed = resolve })
const server = createServer(async (request, response) => {
  const url = new URL(request.url ?? '/', 'http://127.0.0.1')
  if (url.pathname === '/v1/watch/live') {
    feedRequests += 1
    if (request.headers.cookie || request.headers.authorization) credentialHeaders += 1
    if (feedRequests === 1) {
      await firstFeed
    }
    response.writeHead(200, {
      'content-type': 'application/json; charset=utf-8',
      'cache-control': 'no-store',
      'x-content-type-options': 'nosniff',
    })
    response.end(fixture)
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
  await page.goto(`http://127.0.0.1:${port}/`, { waitUntil: 'load', timeout: 90_000 })
  await page.locator('canvas').waitFor({ state: 'attached', timeout: 90_000 })
  await page.waitForFunction(() => {
    const canvas = document.querySelector('canvas')
    return canvas && canvas.width >= 640 && canvas.height >= 400
  }, undefined, { timeout: 90_000 })
  await waitFor(() => feedRequests >= 1, 30_000, 'WATCH JavaScript bridge did not request the public snapshot')

  const sceneClip = { x: 380, y: 0, width: 1060, height: 900 }
  const before = await page.screenshot({ clip: sceneClip, animations: 'disabled' })
  releaseFirstFeed()
  const output = resolve('test-results')
  await mkdir(output, { recursive: true })
  await waitFor(async () => {
    const after = await page.screenshot({ clip: sceneClip, animations: 'disabled' })
    return !after.equals(before) && after
  }, 15_000, 'Godot canvas did not change after the public snapshot arrived')
  const rendered = await page.screenshot({ path: resolve(output, 'watch-valid-snapshot.png') })

  const browserState = await page.locator('canvas').evaluate(canvas => ({
    width: canvas.width,
    height: canvas.height,
    webgl2: Boolean(canvas.getContext('webgl2')),
  }))
  assert.ok(browserState.width >= 640 && browserState.height >= 400, 'Web export canvas has usable dimensions')
  assert.ok(browserState.webgl2, 'Godot rendered through WebGL2')
  assert.ok(rendered.length > 1000, 'projected WATCH frame contains rendered content')
  assert.ok(await page.screenshot({ clip: sceneClip, animations: 'disabled' }).then(after => !after.equals(before)),
    'authoritative public topology changes the rendered world area')
  assert.equal(credentialHeaders, 0, 'public WATCH fetch must omit cookies and authorization')
  assert.deepEqual(pageErrors, [], 'browser page must not raise uncaught JavaScript errors')
  console.log(JSON.stringify({
    status: 'PASS',
    browser: browser.version(),
    canvas: browserState,
    publicFeedRequests: feedRequests,
    credentialHeaders,
    screenshotBytes: rendered.length,
  }))
} finally {
  releaseFirstFeed()
  if (browser) await browser.close()
  await new Promise(resolve => server.close(resolve))
}

async function waitFor(predicate, timeoutMs, message) {
  const deadline = Date.now() + timeoutMs
  while (Date.now() < deadline) {
    const value = await predicate()
    if (value) return value
    await new Promise(resolve => setTimeout(resolve, 100))
  }
  throw new Error(message)
}
