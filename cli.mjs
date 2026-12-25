#!/usr/bin/env node
// Inspect only. No child process, path lookup inside the evidence, or network.
import { readFileSync, statSync } from 'node:fs';
import { review, budget_plan, compare_runs, gaps_json } from './_build/js/debug/build/recheck.js';
const args = process.argv.slice(2);
function read(file) {
  const st=statSync(file);
  if(!st.isFile()||st.size>8*1024*1024) throw Error('Expected a file up to 8 MiB.');
  return new TextDecoder('utf-8',{fatal:true}).decode(readFileSync(file));
}
try {
  if (args.length===3 && args[0]==='plan') {
    const k=Number(args[1]), budget=Number(args[2]);
    if (![k,budget].every(Number.isSafeInteger)||k<1||k>16||budget<1||budget>65536)
      throw Error('Use 1..16 edits and 1..65536 observations.');
    console.log(budget_plan(k,budget));
  } else if(args.length===3 && args[0]==='compare'){
    const r=JSON.parse(compare_runs(read(args[1]),read(args[2])));
    console.log(JSON.stringify(r,null,2));
    process.exitCode=['recovered','unchanged'].includes(r.status)?0:r.status==='inconclusive'?2:1;
  } else if (args.length===1 || (args.length===2 && args[0]==='explain')) {
    const raw=read(args.at(-1));
    const r=JSON.parse(review(raw));
    if(args.length===1 || !r.findings) {
      console.log(JSON.stringify(r,null,2));
    } else {
      const {edits,fields}=JSON.parse(raw);
      const names=mask=>JSON.stringify(edits.filter((_,i)=>mask&(1<<i)));
      console.log(r.status, 'cases='+r.findings.length,'missing='+r.missing,'inconclusive='+r.inconclusive);
      for(const f of r.findings.filter(f=>f.status!=='match').slice(0,20)){
        const columns=fields.filter((_,i)=>f.changed[i]>0);
        console.log('mask',f.mask,names(f.mask),f.status,'changed='+JSON.stringify(columns),'states='+f.state_changed);
      }
      if(r.findings.filter(f=>f.status!=='match').length>20)console.log('Showing the first 20 non-matching rows. Use JSON mode for all rows.');
      if(r.witness>0) {
        console.log('witness',names(r.witness),'minimum_proven='+r.minimum_proven);
        if(r.masking>0)console.log('passes after adding',names(r.masking & ~r.witness),'masking_proven='+r.masking_proven);
        const g=JSON.parse(gaps_json(r.table));
        for(const [kind,masks] of Object.entries(g))if(masks.length)console.log('check',kind,masks.length,'first masks:',masks.slice(0,10).join(','));
      }
    }
    process.exitCode=r.status==='match'?0:r.status==='mismatch'?1:2;
  } else throw Error('Usage: node cli.mjs [explain] FILE | node cli.mjs compare BEFORE AFTER | node cli.mjs plan EDITS BUDGET');
} catch (error) {
  console.error(error.message);
  process.exitCode=2;
}
