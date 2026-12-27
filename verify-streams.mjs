import {strict as assert} from 'node:assert';
import {closeSync, mkdtempSync, openSync, readFileSync, statSync, writeFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {review,compare_runs} from './_build/js/debug/build/recheck.js';
import {reviewStream,compareStreams} from './streams.mjs';

const dir=mkdtempSync(join(tmpdir(),'recheck-lines-'));
let sequence=0;
const fixture=bytes=>{
  const file=join(dir,String(++sequence)+'.jsonl');
  writeFileSync(file,bytes);
  return file;
};
const run=(exit,...args)=>{
  const result=spawnSync(process.execPath,['cli.mjs',...args],{encoding:'utf8',timeout:60000});
  assert.equal(result.status,exit,result.stderr);
  return JSON.parse(result.stdout);
};
const read=id=>readFileSync('examples/'+id+'.json','utf8');
function lines(raw) {
  const s=JSON.parse(raw);
  const [zero,...rest]=s.cases;
  return [{...s,cases:[zero]}, ...rest].map(x=>JSON.stringify(x));
}
const wire=new Map();
for (const id of ['java35','java35-rebuild','java317','python-time','python-hash','moon-js','moon-wasm-gc']) {
  const data=read(id);
  const file=fixture(lines(data).join('\r\n')+'\r\n');
  wire.set(id,file);
  const full=JSON.parse(review(data));
  const s=reviewStream(file,1);
  for(const field of ['status','table','missing','inconclusive']) assert.equal(s[field],full[field]);
  for(const field of ['witness','masking']) assert.equal(s.plan[field],full[field]);
}
for (const a of wire.keys()) for(const b of wire.keys()){
  assert.deepEqual(compareStreams(wire.get(a),wire.get(b)),JSON.parse(compare_runs(read(a),read(b))));
}

const left=wire.get('python-time'),right=wire.get('python-hash');
assert.equal(run(1,'stream',left).status,'mismatch');
assert.equal(run(0,'stream',right).status,'match');
assert.equal(run(0,'compare-stream',left,right).status,'recovered');
assert.equal(run(1,'compare-stream',right,left).status,'regression');
const [head,a,b,c]=lines(read('python-time'));
const partial=fixture(head+'\n'+c);
assert.deepEqual(run(2,'stream',partial,'1').plan.next,[1]);
assert.equal(run(2,'compare-stream',left,partial).status,'inconclusive');
const double=fixture([head,a,b,a.replace('"mask":1','"mask":3')].join('\n'));
assert.equal(reviewStream(double,2).table,'=?=?');
const blank=fixture(head+'\n\n'+a);
const oversize=fixture(head+'\n'+a+' '.repeat(8*1024*1024));
for (const file of [blank,oversize,fixture(''),fixture([head,a,c,b].join('\n')),
    fixture([head,a,b,c,c].join('\n')),fixture(Buffer.from([0xff,0x0a])),
    fixture(head+'\n'+a.replace('"mask":1','"mask":1.000000000000000001'))]) {
  assert.equal(reviewStream(file,4).status,'invalid-evidence');
  assert.equal(compareStreams(file,right).status,'inconclusive');
}
// Make the two bytes of a UTF-8 character straddle a disk-read boundary.
const at=head.indexOf('separator');
assert(at>0);
const wide=' '.repeat(65535-at)+head.replace('separator','é');
assert.equal(reviewStream(fixture([wide,a,b,c].join('\n')),2).table,'=S==');
console.log('PASS streams: seven fixtures, 49 ordered comparisons, CLI exits, aliases, truncation and UTF-8 framing');

if(process.argv.includes('--large')) {
  // Generate input records only. This is a scale test, not 65,536 builds.
  const N=65536, names=['before','after'].map(x=>join(dir,x+'.jsonl'));
  const point=(m,value)=>({input:'s'+m,context:'scale',exit_code:0,states:[],values:[value]});
  const base=point(0,0);
  const row=(m,x)=>({mask:m,base,incremental:point(m,x),clean_a:point(m,m),clean_b:point(m,m)});
  for(const [i,file] of names.entries()) {
    const fd=openSync(file,'wx');
    try {
      const header={schema:'recheck/v2',edits:Array.from({length:16},(_,i)=>'e'+i),
        fields:['v'],samples:1,abs_tol:[0],cases:[row(0,0)]};
      let group=JSON.stringify(header)+'\n';
      for(let m=1;m<N;m++){
        group+=JSON.stringify(row(m,i===0&&m===32768 ? 0 : m))+'\n';
        if(m%256===255){writeFileSync(fd,group);group=''}
      }
      assert.equal(group,'');
    } finally {closeSync(fd)}
    assert(statSync(file).size>8*1024*1024);
  }
  const s=run(1,'stream',names[0]);
  assert.equal(s.table.length,N);
  assert.equal(s.plan.witness,32768);
  assert.equal(s.plan.masking,32769);
  assert(s.plan.selection_proven && s.plan.unresolved===0);
  const cmp=run(0,'compare-stream',...names);
  assert.deepEqual(cmp,{status:'recovered',reason:'',recovered:[32768],regressed:[],remaining:[],compared:N});
  console.log('PASS large: bytes='+names.map(n=>statSync(n).size).join('/')+' rows='+N+' recovered=32768 masking=32769');
}
