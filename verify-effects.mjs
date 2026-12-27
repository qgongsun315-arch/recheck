// Two independent enumerators. One groups outcomes by the other settings.
// The other compares every pair of masks and classifies changes in the oracle.
import {strict as assert} from 'node:assert';
import {effects_json,profile_json} from './_build/js/debug/build/recheck.js';

function oracle(s) {
  const outcomes=Array.from(s,c=>c==='?'?null:Number(c!=='='));
  const k=Math.log2(s.length), settings=[], interactions=[];
  for(let i=0;i<k;i++) {
    const edges={bit:i,to_failure:0,to_pass:0,unchanged:0,unresolved:0};
    for(let m=0;m<s.length;m++) if(!((m>>i)%2)) {
      const a=outcomes[m],b=outcomes[m+2**i];
      if(a===null||b===null) edges.unresolved++;
      else if(a===b) edges.unchanged++;
      else if(!a) edges.to_failure++;
      else edges.to_pass++;
    }
    settings.push(edges);
    for(let j=i+1;j<k;j++) {
      const squares={bit_a:i,bit_b:j,observed:0,unresolved:0,crossovers:0,first_corner:-1};
      for(let m=0;m<s.length;m++) if(!((m>>i)%2)&&!((m>>j)%2)){
        const values=[m,m+2**i,m+2**j,m+2**i+2**j].map(n=>outcomes[n]);
        if(values.includes(null)){squares.unresolved++;continue}
        squares.observed++;
        if(['1001','0110'].includes(values.join(''))){
          squares.crossovers++;
          if(squares.first_corner===-1)squares.first_corner=m;
        }
      }
      interactions.push(squares);
    }
  }
  const count=v=>outcomes.filter(x=>x===v).length;
  return {failures:count(1),passes:count(0),unresolved:count(null),settings,interactions};
}
for(let id=0;id<4**8;id++){
  const cells=id.toString(4).padStart(8,'0').replace(/\d/g,c=>'=SD?'[c]);
  assert.deepEqual(JSON.parse(profile_json(cells)),oracle(cells),cells);
}
const large=JSON.parse(profile_json('=SD='.repeat(16384)));
assert.equal(large.interactions.length,120);
assert.equal(large.interactions[0].crossovers,16384);
assert.equal(large.interactions.filter(x=>x.crossovers).length,1);

const weight=n=>n.toString(2).replaceAll('0','').length;
const point=(input,val)=>({context:'field-check',input,exit_code:0,states:[],values:[val]});
const base=point('v0',0);
let seed=986701;
const rand=n=>{seed=(Math.imul(seed,1664525)+1013904223)>>>0;return Math.floor(seed/4294967296*n)};
function check(k) {
  const data={schema:'recheck/v2',edits:Array.from({length:k},(_,i)=>'edit'+i),fields:['reading'],
    abs_tol:[0],samples:1,cases:[]};
  const states=[];
  for(let m=0;m<2**k;m++){
    if(m&&rand(7)===0) {states.push(null);continue}
    const target=m?rand(5):0, actual=m&&rand(2)?rand(5):target;
    const key='v'+m;
    data.cases.unshift({mask:m,base,incremental:point(key,actual),clean_a:point(key,target),clean_b:point(key,target)});
    states.push({actual,target,pass:target===actual});
  }
  const report=JSON.parse(effects_json(JSON.stringify(data)));
  assert.equal(report.pairs,k*2**(k-1));
  for(let bit=0;bit<k;bit++){
    const stats={bit,pass_to_pass:0,pass_to_fail:0,fail_to_fail:0,fail_to_pass:0,unresolved:0,
      stable_target:0,unchanged_output:0,changed_target:0,boundary:0};
    const examples=new Map();
    for(let a=0;a<states.length;a++)for(let b=a+1;b<states.length;b++){
      if((a^b)!==2**bit) continue;
      const x=states[a],y=states[b];
      if(!x||!y){stats.unresolved++;continue}
      stats[(x.pass?'pass':'fail')+'_to_'+(y.pass?'pass':'fail')]++;
      if(x.pass===y.pass)continue;
      const label=x.pass?'exposed':x.target===y.target?'stable-target':x.actual===y.actual?'unchanged-output':'changed-target';
      if(!x.pass)stats[label.replace('-','_')]++;
      if(!examples.has(label)||weight(a)<weight(examples.get(label)))examples.set(label,a);
    }
    assert.deepEqual(report.edits[bit],stats);
    const out=report.examples.filter(t=>t.bit===bit);
    assert.equal(out.length,examples.size);
    for(const item of out){
      assert.equal(examples.get(item.relation),item.from_mask);
      assert.equal(item.to_mask,item.from_mask+2**bit);
    }
  }
}
for(let i=0;i<512;i++)check(1+i%7);
console.log('PASS effects: 65536 full and partial profiles, 512 observation suites and the 16-setting limit');
