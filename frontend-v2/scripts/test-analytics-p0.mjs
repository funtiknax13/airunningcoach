import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import assert from 'node:assert/strict'
import { webcrypto } from 'node:crypto'
import { test } from 'node:test'

const script = readFileSync(new URL('../public/analytics-p0.js', import.meta.url), 'utf8')
function browser({ storage = new Map(), query = '', blocked = false, metrikaBlocked = true } = {}) {
  const calls = [], goals = []
  const element = () => ({ style: {}, appendChild() {}, setAttribute() {}, remove() {} })
  const document = { readyState: 'loading', addEventListener() {}, getElementById() { return null },
    createElement: element, documentElement: element() }
  const window = {
    document, location: { search: query }, crypto: webcrypto, setTimeout, clearTimeout,
    localStorage: {
      getItem(k) { if (blocked) throw Error('blocked'); return storage.get(k) ?? null },
      setItem(k, v) { if (blocked) throw Error('blocked'); storage.set(k, v) },
      removeItem(k) { if (blocked) throw Error('blocked'); storage.delete(k) },
    },
    fetch: async (url, options) => { calls.push(JSON.parse(options.body)); return { ok: true, json: async () => ({ accepted: true }) } },
    ...(metrikaBlocked ? {} : { ym: (...args) => goals.push(args) }),
  }
  vm.runInNewContext(script, { window, URLSearchParams, Uint8Array, Array, Date, Promise, AbortController })
  return { analytics: window.CoachAnalytics, calls, goals, storage }
}
const query = '?utm_source=threads&utm_medium=organic&utm_campaign=coach_return_202612&utm_content=qa_001'

test('no consent means no tracking key, stored UTM or request', () => {
  const b = browser({ query })
  assert.equal(b.calls.length, 0)
  assert.equal(b.storage.size, 0)
  assert.equal(b.analytics.metadata().attribution_status, 'no_consent')
})
test('consented first touch survives calculator, SPA/direct revisit, refresh and different campaign', async () => {
  const storage = new Map([['analytics_consent_v1', 'true']])
  const first = browser({ storage, query }); await first.analytics.flush()
  assert.equal(first.analytics.metadata().utm_content, 'qa_001')
  const refreshed = browser({ storage, query }); await refreshed.analytics.flush()
  assert.equal(refreshed.calls.length, 0)
  const direct = browser({ storage });
  assert.equal(direct.analytics.metadata().utm_source, 'threads')
  const another = browser({ storage, query: '?utm_source=other&utm_content=second' })
  assert.equal(another.analytics.metadata().utm_content, 'qa_001')
})
test('first touch expires at 30 days and direct cannot revive expired attribution', () => {
  const storage = new Map([['analytics_consent_v1', 'true'], ['analytics_first_touch_v1', JSON.stringify({ at: Date.now() - 31 * 86400000, values: { utm_source: 'old' } })]])
  const direct = browser({ storage })
  assert.equal(direct.analytics.metadata().attribution_status, 'unknown')
  const tagged = browser({ storage, query })
  assert.equal(tagged.analytics.metadata().utm_source, 'threads')
})
test('invalid URLs/email/token query are not retained, including content', () => {
  const b = browser({ storage: new Map([['analytics_consent_v1', 'true']]), query: '?utm_source=threads&utm_content=person%40example.com&token=PRIVATE&referrer=PRIVATE' })
  const data = JSON.stringify(b.analytics.metadata())
  assert.ok(!data.includes('PRIVATE') && !data.includes('example.com'))
  assert.equal(b.analytics.metadata().utm_content, undefined)
})
test('blocked storage/metrika does not break registration', async () => {
  const blocked = browser({ query, blocked: true })
  await blocked.analytics.startRegistration()
  assert.equal(blocked.analytics.metadata().attribution_status, 'storage_unavailable')
  const b = browser({ query, storage: new Map([['analytics_consent_v1', 'true']]) })
  await b.analytics.startRegistration(); b.analytics.registered(); await b.analytics.flush()
  assert.equal(b.calls.filter(c => c.event === 'registration_started').length, 1)
})
test('registration render and repeated success are deduplicated; Metrika receives no IDs', async () => {
  const b = browser({ query, metrikaBlocked: false, storage: new Map([['analytics_consent_v1', 'true']]) })
  await b.analytics.startRegistration(); await b.analytics.startRegistration()
  b.analytics.registered(); b.analytics.registered()
  assert.equal(b.calls.filter(c => c.event === 'registration_started').length, 1)
  assert.equal(b.goals.filter(args => args[2] === 'registered').length, 1)
  assert.equal(b.goals.filter(args => args[2] === 'registration_started').length, 1)
  assert.ok(b.goals.every(args => args.length === 3))
})
