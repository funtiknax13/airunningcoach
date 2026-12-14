import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import ts from 'typescript'

const source = readFileSync(new URL('../src/utils/analyticsPeriod.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { presetRange, periodRequest, matchesPeriod } = await import('data:text/javascript;base64,' + Buffer.from(js).toString('base64'))

for (const days of [7, 14, 30, 90]) test(`UTC preset ${days} days is the same API and archive range`, () => {
  const selection = presetRange(days, new Date('2026-12-15T01:00:00+05:00'))
  const body = periodRequest('range', selection.from, selection.through, false)
  assert.equal(body.to_exclusive, '2026-12-14')
  assert.equal((Date.parse(body.to_exclusive) - Date.parse(body.from_date)) / 86400000, days)
  assert.ok(matchesPeriod({ from: body.from_date, to_exclusive: body.to_exclusive, mode: 'range' }, body))
  assert.ok(!matchesPeriod({ from: '2026-06-12', to_exclusive: '2026-12-15', mode: 'all_time' }, body))
})
test('custom inclusive dates, leap day and all time are explicit', () => {
  assert.deepEqual(periodRequest('range', '2024-02-29', '2024-03-01', true), {
    period_mode:'range', from_date:'2024-02-29', to_exclusive:'2024-03-02', include_excluded:true })
  const all = periodRequest('all_time', 'invalid', '', false)
  assert.equal(all.from_date, null); assert.equal(all.to_exclusive, null)
  assert.ok(matchesPeriod({ mode:'all_time' }, all))
  for (const [lo, hi] of [['2026-02-30','2026-03-01'], ['',''], ['2026-12-15','2026-12-14']]) {
    assert.throws(() => periodRequest('range', lo, hi, false))
  }
})
