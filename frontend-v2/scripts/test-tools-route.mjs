import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import assert from 'node:assert/strict'
import { test } from 'node:test'

const html = readFileSync(new URL('../public/tools/generator-marshrutov/index.html', import.meta.url), 'utf8')
const generate = html.slice(html.indexOf('async function generate(){'), html.indexOf('\nfunction drawRoute('))

async function run(response, failure) {
  const messages = []
  const drawn = []
  const button = { disabled: false }
  const veils = []
  const context = {
    state: { start: { lat: 55, lng: 37 }, km: 5 },
    $: () => button,
    veil: on => veils.push(on),
    toast: msg => messages.push(msg),
    drawRoute: data => drawn.push(data),
    fetch: async () => { if (failure) throw failure; return response },
  }
  vm.runInNewContext(generate, context)
  await context.generate()
  assert.equal(button.disabled, false)
  assert.deepEqual(veils, [true, false])
  return { messages, drawn }
}

test('route API errors retain meaningful backend explanation', async () => {
  const { messages } = await run(new Response(JSON.stringify({ detail: 'Provider unavailable' }), { status: 503 }))
  assert.deepEqual(messages, ['Provider unavailable'])
})

test('HTML gateway response and validation objects give readable errors', async () => {
  for (const response of [new Response('<html>gateway</html>', { status: 504 }),
    new Response(JSON.stringify({ detail: [{ msg: 'invalid' }] }), { status: 422 })]) {
    const { messages, drawn } = await run(response)
    assert.equal(drawn.length, 0)
    assert.equal(typeof messages[0], 'string')
    assert.ok(!messages[0].includes('[object Object]'))
    assert.ok(!messages[0].includes('<html>'))
  }
})

test('valid route is passed to the map, network failure releases controls', async () => {
  const result = await run(new Response(JSON.stringify({ coords: [[37, 55], [37.1, 55.1]] })))
  assert.equal(result.drawn.length, 1)
  assert.equal(result.messages.length, 0)
  const failure = await run(null, new Error('offline'))
  assert.equal(failure.drawn.length, 0)
  assert.match(failure.messages[0], /offline/)
})
