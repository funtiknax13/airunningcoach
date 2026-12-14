import { readFileSync } from 'node:fs'
import vm from 'node:vm'
import assert from 'node:assert/strict'
import { test } from 'node:test'
import ts from 'typescript'
const source=readFileSync(new URL('../src/utils/surveyVisits.ts',import.meta.url),'utf8').replace(/^import .*\n/,'')
const code=ts.transpileModule(source,{compilerOptions:{module:ts.ModuleKind.CommonJS}}).outputText
function app(type='navigate',visible=true) {
  let time=1000000
  const calls=[],events={}
  const document={visibilityState:visible?'visible':'hidden',addEventListener:(name,fn)=>events[name]=fn}
  const exports={}
  const api={getToken:()=> 'synthetic-only',request:(...args)=>{ calls.push(args); return Promise.resolve({ok:true}) }}
  const context={exports,api,document,performance:{getEntriesByType:()=>[{type}]},crypto:{randomUUID:()=>`key-${calls.length}`},Date:{now:()=>time},Promise}
  vm.runInNewContext(code,context)
  return {calls,exports,hide:()=>{document.visibilityState='hidden';events.visibilitychange()},
    show:()=>{document.visibilityState='visible';events.visibilitychange()},advance:ms=>time+=ms}
}
test('one open per app initialization; route changes and repeated auth refresh do not count',()=>{
  const b=app(); b.exports.startSurveyVisits(1); b.exports.startSurveyVisits(1); b.exports.startSurveyVisits(1)
  assert.equal(b.calls.length,1)
})
test('reload is not a new independent visit',()=>{
  const b=app('reload'); b.exports.startSurveyVisits(1)
  assert.equal(b.calls.length,0)
})
test('background/foreground requires thirty minutes after a recorded open',()=>{
  const b=app();b.exports.startSurveyVisits(1);b.hide();b.advance(60000);b.show()
  assert.equal(b.calls.length,1)
  b.hide();b.advance(30*60000);b.show();assert.equal(b.calls.length,2)
})
test('first foreground of a new background document and another account are recorded',()=>{
  const b=app('navigate',false); b.exports.startSurveyVisits(1); assert.equal(b.calls.length,0)
  b.show(); assert.equal(b.calls.length,1)
  b.exports.startSurveyVisits(2); assert.equal(b.calls.length,2)
})
