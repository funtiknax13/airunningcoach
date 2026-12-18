import { readFileSync } from 'node:fs'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import ts from 'typescript'

const source = readFileSync(new URL('../src/utils/coachQuickReplies.ts', import.meta.url), 'utf8')
const js = ts.transpileModule(source, { compilerOptions: { module: ts.ModuleKind.ESNext } }).outputText
const { showEffortReplies, effortReplies } = await import('data:text/javascript;base64,' + Buffer.from(js).toString('base64'))
const analysis = { role: 'ai', context_type: 'auto_analysis' }

test('only the latest activity analysis offers optional effort drafts', () => {
  assert.equal(showEffortReplies([analysis], false, ''), true)
  for (const messages of [[], [analysis, { role: 'user' }],
    [analysis, { role: 'ai', context_type: 'general' }],
    [{ role: 'ai', context_type: 'plan_proposal' }], [{ role: 'user', context_type: 'auto_analysis' }]]) {
    assert.equal(showEffortReplies(messages, false, ''), false)
  }
})

test('suggestions do not interrupt typing or overwrite a composed message', () => {
  assert.equal(showEffortReplies([analysis], true, ''), false)
  assert.equal(showEffortReplies([analysis], false, 'My own answer'), false)
  assert.deepEqual(effortReplies, ['easy', 'moderate', 'hard', 'discomfort'])
})
