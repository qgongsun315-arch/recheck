// External equality oracle for a completed, non-confidential TypeScript run.
// Only the controlled output alphabet is materialized. No reported file names
// are interpreted as paths and no commands are taken from the input.
import {strict as assert} from 'node:assert';
import {spawnSync} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdtempSync,readFileSync,writeFileSync,statSync} from 'node:fs';
import {tmpdir} from 'node:os';
import {join,resolve} from 'node:path';
import {profile_json,condition_json,review} from '../../_build/js/debug/build/recheck.js';

const dir=resolve(process.argv[2]??'runs/ts');
const work=mkdtempSync(join(tmpdir(),'rc-git-baseline-'));
function read(name) {
  const path=join(dir,name+'.json');
  const st=statSync(path);
  assert(st.isFile() && st.size<=8388608);
  return readFileSync(path);
}
const report=JSON.parse(read('report'));
assert.equal(report.environment.compiler,'5.9.3');
assert.equal(report.factorial.configurations.length,16,'Run the collector with --factorial');
assert.deepEqual(report.factorial.axes,['definition','middle','client','compiler']);
const labels=new Set(['absent','cents=259']);
function materialize(id,observation) {
  assert.equal(observation.exit_code,0);
  assert(Array.isArray(observation.states) && observation.states.length===1 && labels.has(observation.states[0]));
  const text=observation.states[0];
  assert.deepEqual(observation.values,[Number(text!=='absent')]);
  writeFileSync(join(work,id),text+'\n',{flag:'wx'});
}
function differs(a,b) {
  const p=spawnSync('git',['--no-pager','diff','--no-index','--no-ext-diff','--no-textconv','--quiet','--',a,b],
                    {cwd:work,timeout:10000,windowsHide:true});
  assert([0,1].includes(p.status),'git diff --no-index did not return a valid comparison');
  return p.status===1;
}
let git='', incremental='', cleanPairs=0;
for(let i=0;i<16;i++){
  const entry=report.factorial.configurations[i];
  assert.equal(entry.build_exit,0);
  const bytes=read('factor-'+String(i).padStart(2,'0'));
  assert.equal(i,entry.id);
  assert.equal(createHash('sha256').update(bytes).digest('hex'),entry.sha256);
  const data=JSON.parse(bytes);
  assert.deepEqual(data.edits,['type-to-class']);
  assert.equal(data.cases.length,2);
  const edit=data.cases.find(t=>t.mask===1);
  for(const k of ['base','incremental','clean_a','clean_b'])materialize(i+'-'+k,edit[k]);
  const path=k=>i+'-'+k;
  assert(!differs(path('clean_a'),path('clean_b')),'Unstable Git references');
  cleanPairs++;
  const left=differs(path('incremental'),path('clean_a'));
  const right=differs(path('incremental'),path('clean_b'));
  assert.equal(left,right);
  const sameAsBaseline=!differs(path('base'),path('incremental'));
  git+=!left?'=':sameAsBaseline?'S':'D';
  const actual=JSON.parse(review(bytes.toString('utf8')));
  assert.equal(actual.table[0],'=');
  assert.equal(actual.table,entry.table);
  incremental+=actual.table[1];
}
assert.equal(git,incremental);
assert.equal(incremental,report.factorial.cells);
const summary=JSON.parse(profile_json(incremental));
assert.deepEqual(summary,report.factorial.analysis);
const levelCounts=report.factorial.axes.map((setting,bit)=>{
  const failures=[0,0];
  for(let i=0;i<16;i++)if(git[i]!=='=')failures[(i>>bit)&1]++;
  return {setting,failures,cases_per_level:8};
});
const conditions=[];
for(const [i,cell] of [...git].entries())if(cell!=='='){
  const c=JSON.parse(condition_json(incremental,i));
  assert.deepEqual(c,report.factorial.conditions[i]);
  const matches=(m,mask)=>(m&mask)===(i&mask);
  const sufficient=mask=>[...git].every((out,j)=>!matches(j,mask)||out!=='=');
  const count=mask=>mask.toString(2).split('1').length-1;
  const order=Array.from({length:16},(_,j)=>j).sort((a,b)=>count(a)-count(b)||a-b);
  assert.equal(c.fixed_mask,order.find(sufficient));
  for(const b of c.blockers){
    assert(!b.missing&&git[b.configuration]==='=');
    assert.equal((i^b.configuration)&c.fixed_mask,1<<b.bit);
  }
  conditions.push(c.fixed_mask);
}
const record={cases:16,clean_pairs:cleanPairs,git_table:git,recheck_table:incremental,
  detected:summary.failures,missed_by_build_exit_alone:summary.failures,levels:levelCounts,
  interactions:summary.interactions.filter(p=>p.crossovers>0),minimum_masks:conditions};
console.log('Git baseline '+JSON.stringify(record));
console.log('PASS Git baseline: 16 runtime comparisons, both clean references, independent subset check');
