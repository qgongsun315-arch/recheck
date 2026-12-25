#!/usr/bin/env node
// Inspect only. No child process, path lookup inside the evidence, or network.
import { readFileSync, statSync } from 'node:fs';
import { review, budget_plan } from './_build/js/debug/build/recheck.js';
const args = process.argv.slice(2);
try {
  if (args.length===3 && args[0]==='plan') {
    const k=Number(args[1]), budget=Number(args[2]);
    if (![k,budget].every(Number.isSafeInteger)||k<1||k>16||budget<1||budget>65536)
      throw Error('Use 1..16 edits and 1..65536 observations.');
    console.log(budget_plan(k,budget));
  } else if (args.length===1) {
    const st=statSync(args[0]);
    if(!st.isFile()||st.size>8*1024*1024) throw Error('Expected a file up to 8 MiB.');
    const text=new TextDecoder('utf-8',{fatal:true}).decode(readFileSync(args[0]));
    const r=JSON.parse(review(text));
    console.log(JSON.stringify(r,null,2));
    process.exitCode=r.status==='match'?0:r.status==='mismatch'?1:2;
  } else throw Error('Usage: node cli.mjs evidence.json | node cli.mjs plan EDITS BUDGET');
} catch (error) {
  console.error(error.message);
  process.exitCode=2;
}
