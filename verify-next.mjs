// Derive the selected pair by enumeration. No call to Recheck's selector.
import {strict as assert} from 'node:assert';
import {recommend_json} from './_build/js/debug/build/recheck.js';

const order = [1, 2, 4, 3, 5, 6, 7];
function pick(cells) {
  const w = order.find(i => cells[i] === 'D' || cells[i] === 'S');
  const p = w && order.find(i => i !== w && (w | i) === i && cells[i] === '=');
  return [w ?? -1, p ?? -1];
}

let tested = 0;
for (let id=0; id<4**7; id++) {
  const table = '=' + id.toString(4).padStart(7,'0').replace(/\d/g, d => '=SD?'[d]);
  const cells = [...table];
  const [w, p] = pick(cells);
  const holes = order.filter(m => cells[m] === '?');
  const fails = [], passes = [];
  for (const m of holes) {
    cells[m] = 'S';
    if (pick(cells)[0] !== w) fails.push(m);
    cells[m] = '=';
    if (pick(cells)[1] !== p) passes.push(m);
    cells[m] = '?';
  }
  let stable = true;
  function complete(i) {
    if (i === holes.length) {
      const [a, b] = pick(cells);
      if (a !== w || b !== p) stable = false;
      tested++;
      return;
    }
    for (const flag of '=SD') {
      cells[holes[i]] = flag;
      complete(i + 1);
    }
    cells[holes[i]] = '?';
  }
  complete(0);
  const next = [...fails, ...passes];
  for (const limit of [1, 3, 7]) {
    const plan = JSON.parse(recommend_json(table, limit));
    assert.deepEqual(plan, {witness:w, masking:p, unresolved:holes.length,
      witness_blockers:fails.length, masking_blockers:passes.length,
      selection_proven:stable, next:next.slice(0,limit)}, table);
  }
}
assert.equal(tested, 6 ** 7);
const huge = JSON.parse(recommend_json('=S' + '?'.repeat(65533) + '=', 3));
assert.equal(huge.masking_blockers, 32766);
assert.equal(huge.witness_blockers, 0);
assert.deepEqual(huge.next, [3,5,9]);
const completePair = JSON.parse(recommend_json('=S?=' + '?'.repeat(65532),1));
assert(completePair.selection_proven && completePair.unresolved === 65533);
console.log('PASS next: 16384 tables, 279936 completions, 3 budgets and a 65536-mask check');
