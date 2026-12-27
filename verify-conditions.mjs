import {strict as assert} from 'node:assert';
import {condition_json} from './_build/js/debug/build/recheck.js';

// An independent oracle: enumerate all subcubes and every completion of the
// unknown cells. Never consult the implementation's subset propagation.
const ids = [0,1,2,3,4,5,6,7], order = [0,1,2,4,3,5,6,7];
const weight = m => m.toString(2).split('1').length-1;
const matches = (i,f,a) => (i & f) === (a & f);
const failure = x => x === 'S' || x === 'D';
let anchors = 0, completions = 0;
for(let code=0;code<3**8;code++){
  const cells = code.toString(3).padStart(8,'0').replace(/\d/g,c=>'=S?'[c]);
  const full=[...cells];
  for(const a of ids){
    if(!failure(cells[a]))continue;
    const got = JSON.parse(condition_json(cells,a));
    const choices = new Set();
    const holes = ids.filter(i=>cells[i]==='?');
    function fill(k) {
      if(k===holes.length){
        choices.add(order.find(m=>ids.every(i=>!matches(i,m,a)||failure(full[i]))));
        completions++;
        return;
      }
      for(const ch of '=D'){
        full[holes[k]]=ch;
        fill(k+1);
      }
      full[holes[k]]='?';
    }
    fill(0);
    const masks = order.filter(m=>choices.has(m));
    const f = masks.at(-1);
    assert.equal(got.fixed_mask,f);
    assert.equal(got.levels,a & f);
    assert.equal(got.minimum_bits,weight(f));
    assert.equal(got.lower_bound,weight(masks[0]));
    assert.equal(got.minimum_proven,weight(f)===weight(masks[0]));
    assert.equal(got.selection_proven,masks.length===1);
    assert.equal(got.matched_failures,ids.filter(i=>matches(i,f,a)).length);
    assert(ids.every(i=>!matches(i,f,a)||failure(cells[i])));
    const blockers=[];
    for(let bit=0;bit<3;bit++){
      if(!(f & (1<<bit))) continue;
      const other=f-(1<<bit);
      const candidates=ids.filter(i=>matches(i,other,a)&&!failure(cells[i]));
      const pick=candidates.find(i=>cells[i]==='=')??candidates[0];
      assert.notEqual(pick,undefined);
      blockers.push({bit,configuration:pick,missing:cells[pick]==='?'});
    }
    assert.deepEqual(got.blockers,blockers);
    anchors++;
  }
}
assert.equal(anchors,17496);
assert.equal(completions,131072);
const longest=JSON.parse(condition_json('S==D'.repeat(16384),65535));
assert.equal(longest.fixed_mask,3);
assert.equal(longest.levels,3);
assert.equal(longest.matched_failures,16384);
console.log('PASS conditions: 17496 failing anchors, 131072 completed configurations, 65536-cell stress');
