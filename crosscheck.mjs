// Independent exhaustive oracle over all 4^7 tables with a good baseline.
import { strict as assert } from 'node:assert';
import { min_witness, masking_case } from './_build/js/debug/build/recheck.js';
const order = [1, 2, 4, 3, 5, 6, 7]; // size first, then unsigned ID
let checks = 0;
for (let i = 0; i < 4**7; i++) {
  const table = '=' + i.toString(4).padStart(7,'0').replace(/[0-3]/g,x=>'=SD?'[+x]);
  const failures = order.filter(m => 'SD'.includes(table[m]));
  assert.equal(min_witness(table), failures[0] ?? -1);
  for (const m of failures) {
    const superset = order.find(k => table[k]==='=' && [1,2,4].every(b => !(m&b) || (k&b)));
    assert.equal(masking_case(table,m), superset ?? -1);
    checks++;
  }
}
console.log('PASS 16384 tables and',checks,'masking queries');
