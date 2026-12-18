import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import assert from 'node:assert/strict'
import { test } from 'node:test'

const source = readFileSync(new URL('../public/sw.js', import.meta.url), 'utf8')
function worker({ cached, failNetwork = false, failCache = false } = {}) {
  const listeners = {}
  const calls = []
  const fresh = new Response('fresh')
  const context = {
    self: { location: { origin: 'https://app.example' }, addEventListener: (name, fn) => { listeners[name] = fn } },
    URL,
    fetch: async request => {
      calls.push(request.url)
      if (failNetwork) throw new TypeError('Failed to fetch')
      return fresh
    },
    caches: {
      match: async () => cached,
      open: async () => ({ put: async () => { if (failCache) throw new Error('Cache unavailable') } }),
    },
  }
  vm.runInNewContext(source, context)
  function fetch(url, method = 'GET') {
    const waits = []
    const event = {
      request: { url, method, mode: 'cors' },
      respondWith: p => { event.response = p },
      waitUntil: p => waits.push(p),
    }
    listeners.fetch(event)
    return { event, waits }
  }
  return { fetch, calls }
}

test('third-party maps, API and POST bypass the SPA cache', () => {
  const sw = worker()
  for (const [url, method] of [
    ['https://tiles.openfreemap.org/planet', 'GET'],
    ['https://app.example/api/tools/route', 'POST'],
    ['https://app.example/api/user', 'GET'],
    ['https://app.example/other', 'POST'],
  ]) assert.equal(sw.fetch(url, method).event.response, undefined)
  assert.equal(sw.calls.length, 0)
})

test('offline revalidation keeps cached resource and settles worker lifetime', async () => {
  const sw = worker({ cached: new Response('cached'), failNetwork: true })
  const { event, waits } = sw.fetch('https://app.example/assets/app.js')
  assert.equal(await (await event.response).text(), 'cached')
  await Promise.all(waits)
})

test('failed cache write keeps successful network response', async () => {
  const sw = worker({ failCache: true })
  const { event, waits } = sw.fetch('https://app.example/assets/app.js')
  assert.equal(await (await event.response).text(), 'fresh')
  await Promise.all(waits)
})

test('real uncached network failure still reaches the requesting application', async () => {
  const sw = worker({ failNetwork: true })
  const { event, waits } = sw.fetch('https://app.example/assets/app.js')
  await assert.rejects(event.response, /Failed to fetch/)
  await Promise.all(waits)
})
