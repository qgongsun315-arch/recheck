// Independent brute-force proper-subset and superset checks.
import {strict as assert} from 'node:assert';
import {frontier_json, review, budget_plan} from './_build/js/debug/build/recheck.js';
const weight=x=>x.toString(2).split('1').length-1;
function oracle(table){
 const ids=Array.from(table.keys());
 const failures=ids.filter(i=>'DS'.includes(table[i]));
 const inside=(a,b)=>a!==b && (a|b)===b;
 return failures.filter(m=>!failures.some(k=>inside(k,m))).map(mask=>{
   const certified=!ids.some(k=>inside(k,mask)&&table[k]==='?');
   const best=ids.filter(k=>inside(mask,k)&&table[k]==='=').sort((a,b)=>weight(a)-weight(b)||a-b);
   return {mask,certified,nearest_pass:best[0]??-1};
 });
}
function check(t){assert.deepEqual(JSON.parse(frontier_json(t)),oracle([...t]));}
for(let i=0;i<4**7;i++)check('='+i.toString(4).padStart(7,'0').replace(/[0-3]/g,x=>'=SD?'[+x]));
let seed=171;
function rnd(){seed=(Math.imul(seed,1664525)+1013904223)>>>0;return seed>>>24}
for(let i=0;i<256;i++){
 const n=2**(4+i%5);
 check('='+Array.from({length:n-1},()=>('==SD???D'[rnd()%8])).join(''));
}
for(const invalid of ['','=','=S?','===Z','S==='])assert.equal(frontier_json(invalid),'null');
const huge='='+ 'S'.repeat(65534) + '=';
const top=JSON.parse(frontier_json(huge));
assert.equal(top.length,16);
assert.ok(top.every(t=>t.certified&&t.nearest_pass===65535));
for(let k=1;k<=16;k++){
 const plan=JSON.parse(budget_plan(k,65536));
 assert.equal(new Set(plan).size,2**k);
 assert.deepEqual(plan.slice(0,2),[0,(1<<k)-1]);
}
for(const raw of ['{','{"schema":"bad"}','[]','null'])assert.equal(JSON.parse(review(raw)).status,'invalid-evidence');
console.log('PASS frontier: 16384 exhaustive, 256 seeded tables, 65536-mask stress, budgets k=1..16');
