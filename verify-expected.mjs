// A small independent integer oracle. No calls into the library to compute expected answers.
import {strict as assert} from 'node:assert';
import {spawnSync} from 'node:child_process';
import {readFileSync} from 'node:fs';
import {expect_json} from './_build/js/debug/build/recheck.js';

const run=(suite,spec)=>JSON.parse(expect_json(JSON.stringify(suite),JSON.stringify(spec)));
const point=(input,v)=>({input,context:'test-env',exit_code:0,states:[],values:[v]});
const setup=(tolerance,i,a,b,y)=>{
  const control=point('base',0);
  const layout={edits:['price'],samples:1,fields:['amount'],abs_tol:[tolerance]};
  const suite={schema:'recheck/v2',...layout,cases:[
    {mask:1,base:control,incremental:point('edit',i),clean_a:point('edit',a),clean_b:point('edit',b)},
    {mask:0,base:control,incremental:control,clean_a:control,clean_b:control}
  ]};
  const spec={schema:'recheck/expect-v1',context:'test-env',...layout,cases:[
    {mask:0,input:'base',states:[],values:[0]},
    {mask:1,input:'edit',states:[],values:[y]}
  ]};
  return [suite,spec];
};
let count=0, blocked=0, bad=0, common=0;
const values=[-3,-2,-1,0,1,2,3];
for(const tol of [0,1,2])for(const inc of values)for(const a of values)
for(const b of values)for(const y of values){
  const report=run(...setup(tol,inc,a,b,y));
  const apart=(x,z)=>Math.abs(x-z)>tol;
  count++;
  if(apart(a,b)){
    assert.equal(report.status,'inconclusive');
    assert.equal(report.compared,0);
    assert.equal(report.examples.length,0);
    blocked++;
    continue;
  }
  const diff=apart(inc,a)||apart(inc,b);
  const error=diff||[inc,a,b].some(v=>apart(v,y));
  const shared=!diff&&[inc,a,b].every(v=>apart(v,y));
  bad+=Number(error);common+=Number(shared);
  assert.equal(report.status,error?'violated':'verified');
  assert.equal(report.compared,2);
  assert.equal(report.failed,Number(error));
  assert.equal(report.shared_misses,Number(shared));
  assert.equal(report.outputs_differ,Number(diff));
  assert.deepEqual(report.examples,error?[{mask:1,base_wrong:false,incremental_wrong:apart(inc,y),
    clean_a_wrong:apart(a,y),clean_b_wrong:apart(b,y),outputs_differ:diff}]:[]);
}

const suite=readFileSync('examples/price-after.json','utf8');
const rule=readFileSync('examples/price-expected.json','utf8');
function reject(raw,targets){
  const result=JSON.parse(expect_json(raw,targets));
  assert.equal(result.status,'inconclusive');
  assert.equal(result.compared,0);
  assert.equal(result.examples.length,0);
}
for(const replace of [
  s=>s.cases.pop(),
  s=>s.cases[1].clean_a.exit_code=1,
  s=>s.cases[1].incremental.input='other',
  s=>s.cases[1].base.exitCode=0,
  s=>s.cases[1].clean_a.values=[100],
  s=>s.cases[3].mask=2,
  s=>s.fields[0]='other',
  s=>s.abs_tol[0]=1000,
  s=>s.samples=2
]){
  const obj=JSON.parse(suite);replace(obj);reject(JSON.stringify(obj),rule);
}
for(const replace of [
  s=>s.context='another env',
  s=>s.edits.reverse(),
  s=>s.cases[1].input='another snapshot',
  s=>s.cases[1].values=[],
  s=>s.cases[3].mask=4,
  s=>s.cases[1].value=1,
  s=>s.cases.pop(),
  s=>s.cases[0].values=[1e18],
  s=>s.abs_tol[0]=1
]){
  const obj=JSON.parse(rule);replace(obj);reject(suite,JSON.stringify(obj));
}
const compact=JSON.stringify(JSON.parse(rule));
for(const token of ['1.0000000000000001','1e-999','true','4294967297','null','"1"']){
  reject(suite,compact.replace('"mask":1','"mask":'+token));
}
reject(suite, compact.replace('"mask":1','"mask":1,"mask":1'));
const secret='DO-NOT-ECHO-THIS-STATE';
const invalid=JSON.parse(rule);invalid.cases[1].states=[secret];
const out=run(JSON.parse(suite),invalid);
assert.equal(out.shared_misses,1);
assert.ok(!JSON.stringify(out).includes(secret));
const runCLI=(filename,code)=>{
  const result=spawnSync(process.execPath,['cli.mjs','expect','examples/'+filename+'.json',
    'examples/price-expected.json'],{encoding:'utf8',timeout:15000});
  assert.equal(result.status,code,result.stderr);
  return JSON.parse(result.stdout);
};
assert.equal(runCLI('price-after',0).status,'verified');
assert.equal(runCLI('price-before',1).outputs_differ,1);
assert.deepEqual(runCLI('price-shared',1).examples.map(x=>x.mask),[1,3]);
assert.equal(runCLI('telemetry',2).compared,0);
const fail=spawnSync(process.execPath,['cli.mjs','expect',secret,'examples/price-expected.json'],
  {encoding:'utf8',timeout:15000});
assert.equal(fail.status,2);
assert.ok(![fail.stdout,fail.stderr].join('').includes(secret));
console.log('PASS expected: %d integer cases (%d unstable, %d violated, %d shared), strict inputs and CLI',count,blocked,bad,common);
