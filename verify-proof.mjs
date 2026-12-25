// Independent completion oracle for a fixed observed witness.
// Force one missing cell to fail or pass and check whether the best size drops.
import {strict as assert} from 'node:assert';
import {gaps_json} from './_build/js/debug/build/recheck.js';
const order=[1,2,4,3,5,6,7];
const cost=i=>i===undefined?Infinity:i.toString(2).split('1').length-1;
for(let i=0;i<4**7;i++){
  const table='='+i.toString(4).padStart(7,'0').replace(/[0-3]/g,x=>'=SD?'[+x]);
  const fail=t=>order.find(k=>'SD'.includes(t[k]));
  const w=fail(table);
  const got=JSON.parse(gaps_json(table));
  if(w===undefined){assert.equal(got,null);continue}
  const pass=t=>order.find(k=>k!==w && (k|w)===k && t[k]==='=');
  const smaller_failures=[],nearer_passes=[];
  for(let k=1;k<=7;k++){
    if(table[k]!=='?')continue;
    const fill=c=>table.slice(0,k)+c+table.slice(k+1);
    if(cost(fail(fill('S')))<cost(w))smaller_failures.push(k);
    if(cost(pass(fill('=')))<cost(pass(table)))nearer_passes.push(k);
  }
  assert.deepEqual(got,{smaller_failures,nearer_passes});
}
console.log('PASS proof gaps in 16384 partial result tables');
