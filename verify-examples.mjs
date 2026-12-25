// Standalone integer oracle for the bundled fixtures, followed by a comparison
// with the MoonBit engine. None of the fixtures contains an executable command.
import {strict as assert} from 'node:assert';
import {readFileSync} from 'node:fs';
import {review,compare_runs} from './_build/js/debug/build/recheck.js';
const fixtures = new Map();
const cases = ['java35','java35-rebuild','java317','python-time','python-hash','moon-js','moon-wasm-gc'];
function point(o){
  assert.equal(o.exit_code,0);
  assert.equal(o.values.length,1);
  assert.ok(Number.isSafeInteger(o.values[0]));
  return JSON.stringify([o.states,o.values]);
}
for(const id of cases){
  const raw=readFileSync('examples/'+id+'.json','utf8');
  const s=JSON.parse(raw);
  assert.deepEqual(s.abs_tol,[0]);
  const table=s.cases.map(({mask,base,incremental,clean_a,clean_b},i)=>{
    assert.equal(mask,i);
    assert.deepEqual(clean_a,clean_b);
    assert.deepEqual(base,s.cases[0].base);
    assert.equal(incremental.input,clean_a.input);
    assert.equal(incremental.context,clean_a.context);
    return point(incremental)===point(clean_a)?'=':point(incremental)===point(base)?'S':'D';
  }).join('');
  assert.equal(table, ['python-time','java35'].includes(id)?'=S==':'====');
  const result=JSON.parse(review(raw));
  assert.equal(result.table,table);
  assert.equal(result.status,table.includes('S')?'mismatch':'match');
  fixtures.set(id,raw);
}
for(const [before,after,expected] of [
  ['python-time','python-hash','recovered'],
  ['java35','java35-rebuild','recovered'],
  ['java35','java317','inconclusive'],
  ['java35-rebuild','java35','regression']
]){
  const result=JSON.parse(compare_runs(fixtures.get(before),fixtures.get(after)));
  assert.equal(result.status,expected);
}
const alias=JSON.parse(fixtures.get('python-time'));
alias.cases[1]={...alias.cases[3],mask:1};
assert.equal(JSON.parse(review(JSON.stringify(alias))).status,'incomplete');
console.log('PASS seven cross-language fixtures, 112 archived observations, four intervention checks and a duplicate negative control');
