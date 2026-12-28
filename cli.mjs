#!/usr/bin/env node
// Inspect only. No child process, path lookup inside the evidence, or network.
import { closeSync, constants, fstatSync, lstatSync, openSync, readSync } from 'node:fs';
import { checkFiles } from './artifacts.mjs';
import { reviewStream, compareStreams } from './streams.mjs';
import { review, budget_plan, compare_runs, gaps_json, recommend_json, locate_json, effects_json, profile_json, condition_json, expect_json } from './_build/js/debug/build/recheck.js';
const args = process.argv.slice(2);
const VERSION = '0.7.0';
const usage = [
  'node cli.mjs demo',
  'node cli.mjs --version',
  'node cli.mjs [explain] FILE',
  'node cli.mjs compare BEFORE AFTER',
  'node cli.mjs expect SUITE TARGETS',
  'node cli.mjs effects FILE',
  'node cli.mjs profile CELLS',
  'node cli.mjs profile --file CELLS.txt',
  'node cli.mjs condition CELLS FAILING_INDEX',
  'node cli.mjs condition --file CELLS.txt FAILING_INDEX',
  'node cli.mjs locate FILE MASK',
  'node cli.mjs plan EDITS BUDGET',
  'node cli.mjs next FILE [LIMIT]',
  'node cli.mjs files BASE INCREMENTAL CLEAN_A CLEAN_B',
  'node cli.mjs stream FILE.jsonl [LIMIT]',
  'node cli.mjs compare-stream BEFORE.jsonl AFTER.jsonl',
].join('\n').replaceAll('cli.mjs', import.meta.url.endsWith('/recheck.mjs') ? 'recheck.mjs' : 'cli.mjs');

// Synthetic observations for a self-contained first run. Fixture parity is
// tested in the release packer. The example reads no build or user files.
function demo() {
  const point=(mask,price)=>({input:'snapshot-'+mask,context:'synthetic-price-v1',
    states:[],values:[price],exit_code:0});
  const data={schema:'recheck/v2',edits:['price','rebuild','cap'],fields:['price'],
    samples:1,abs_tol:[0],cases:[]};
  for(let mask=0;mask<8;mask++) {
    const expected=(mask&1) && !(mask&4)?200:100;
    data.cases.push({mask,base:point(0,100),incremental:point(mask,mask===1?100:expected),
      clean_a:point(mask,expected),clean_b:point(mask,expected)});
  }
  const raw=JSON.stringify(data);
  const evidence=JSON.parse(effects_json(raw));
  data.cases[1].incremental.values=[200];
  const repair=JSON.parse(compare_runs(raw,JSON.stringify(data)));
  if (evidence.table!=='=S======' || evidence.edits[1].stable_target!==1 ||
      evidence.edits[2].unchanged_output!==1 || repair.status!=='recovered' ||
      repair.compared!==8 || repair.recovered.join()!=='1') {
    throw Error('Unexpected demonstration result.');
  }
  console.log('Recheck '+VERSION+' / synthetic example');
  console.log('A     price change       incremental 100    clean 200    stale-suspect');
  console.log('A+B   rebuild caller     incremental 200    clean 200    stable-target');
  console.log('A+C   apply price cap    incremental 100    clean 100    unchanged-output');
  console.log('After repair: '+repair.status+' mask 1 across '+repair.compared+' cases.');
  console.log('只改价格时仍显示旧值。重编调用方后价格更新，设定价格上限则只是改变了预期。');
  // The target schedule is fixed independently of the observations below.
  const schedule=[100,200,100,200,100,100,100,100];
  const spec={schema:'recheck/expect-v1',context:'synthetic-price-v1',
    edits:['price','rebuild','cap'],fields:['price'],samples:1,abs_tol:[0],
    cases:schedule.map((v,mask)=>({mask,input:'snapshot-'+mask,states:[],values:[v]}))};
  for(const row of data.cases) {
    for(const key of ['incremental','clean_a','clean_b'])row[key].values=[100];
  }
  const shared=JSON.parse(expect_json(JSON.stringify(data),JSON.stringify(spec)));
  if (shared.status!=='violated'||shared.outputs_differ!==0||shared.shared_misses!==2) {
    throw Error('Unexpected shared-error result.');
  }
  console.log('All outputs agree, yet '+shared.shared_misses+' cases miss the required price (A and A+B).');
  console.log('如果三个版本都报 100，用独立价目表仍可发现两处错价。');
}
function write(value, status) {
  console.log(JSON.stringify(value, null, 2));
  process.exitCode = status;
}
function batch(raw, limit) {
  const result = JSON.parse(review(raw));
  if (!['match','mismatch','incomplete'].includes(result.status)) {
    return write({status:result.status, next:[]}, 2);
  }
  const plan = JSON.parse(recommend_json(result.table, limit));
  const byId = new Map(result.findings.map(row => [row.mask, row.status]));
  const order = JSON.parse(raw).edits;
  const probes = plan.next.map((mask, i) => ({
    mask,
    bits: order.map((_,bit)=>bit).filter(bit => mask & (1 << bit)),
    check: i < plan.witness_blockers ? 'earlier-failure' : 'earlier-pass',
    evidence: byId.get(mask) ?? 'missing',
  }));
  write({status:result.status, edit_order:order, ...plan, probes},
    result.status === 'match' ? 0 : result.status === 'mismatch' ? 1 : 2);
}
function read(file) {
  // A path or OS diagnostic must not be copied into a shared result.
  // Read exactly the size we checked, and verify the same snapshot afterwards.
  try {
    const info = lstatSync(file,{bigint:true});
    const stable = st => st.isFile() && ['dev','ino','size','mtimeNs','ctimeNs'].every(k=>info[k]===st[k]);
    if(!info.isFile() || info.size>8388608n) throw Error();
    const fd=openSync(file,constants.O_RDONLY | constants.O_NONBLOCK | constants.O_NOFOLLOW);
    try {
      if(!stable(fstatSync(fd,{bigint:true}))) throw Error();
      const buf=Buffer.alloc(Number(info.size));
      for(let pos=0;pos<buf.length;) {
        const count=readSync(fd,buf,pos,buf.length-pos,null);
        if(count===0) throw Error();
        pos+=count;
      }
      if(!stable(fstatSync(fd,{bigint:true})) || !stable(lstatSync(file,{bigint:true}))) throw Error();
      return new TextDecoder('utf-8',{fatal:true}).decode(buf);
    } finally { closeSync(fd); }
  } catch {
    throw Error('Expected a stable UTF-8 regular file up to 8 MiB.');
  }
}
function gridInput(tokens) {
  if (tokens.length === 1 && tokens[0] !== '--file') return tokens[0];
  if (tokens.length === 2 && tokens[0] === '--file') {
    try {
      const text = read(tokens[1]);
      // Permit one final LF or CRLF, never collapse missing or padded cells.
      if (text.endsWith('\r\n')) return text.slice(0,-2);
      return text.endsWith('\n') ? text.slice(0,-1) : text;
    } catch {
      throw Error('Expected a readable UTF-8 profile file.');
    }
  }
  throw Error(usage);
}
try {
  if (args.length === 1 && args[0] === 'demo') {
    demo();
  } else if (args.length === 1 && args[0] === '--version') {
    console.log(VERSION);
  } else if (args.length === 1 && args[0] === '--help') {
    console.log(usage);
  } else if (args[0] === 'condition' && args.length >= 3) {
    const index = args.at(-1);
    if (!/^(0|[1-9][0-9]{0,4})$/.test(index) || Number(index) > 65535)
      throw Error('Expected a decimal configuration index.');
    const data = JSON.parse(condition_json(gridInput(args.slice(1,-1)),Number(index)));
    if (!data) throw Error('Use a valid configuration table and an observed S or D index.');
    write(data, 1);
  } else if (args[0] === 'profile' && args.length >= 2) {
    const data = JSON.parse(profile_json(gridInput(args.slice(1))));
    if (!data) throw Error('Use a power-of-two table of =, S, D or ? with 2 to 65536 cells.');
    write(data, data.failures ? 1 : data.unresolved ? 2 : 0);
  } else if (args[0] === 'effects' && args.length === 2) {
    const data = JSON.parse(effects_json(read(args[1])));
    write(data, data.status === 'match' ? 0 : data.status === 'mismatch' ? 1 : 2);
  } else if (args[0] === 'locate' && args.length === 3) {
    if (!/^(0|[1-9][0-9]{0,4})$/.test(args[2]) || Number(args[2])>65535)
      throw Error('Pass a decimal mask from 0 to 65535.');
    const data=JSON.parse(locate_json(read(args[1]),Number(args[2])));
    write(data, data.status === 'match' ? 0 :
      data.status === 'mismatch' && data.comparison === 'incremental-vs-clean' ? 1 : 2);
  } else if (args[0] === 'files') {
    const data = checkFiles(args.slice(1));
    write(data, data.status === 'match' ? 0 :
      ['stale-suspect','diverged'].includes(data.status) ? 1 : 2);
  } else if (args[0] === 'compare-stream' && args.length === 3) {
    const data = compareStreams(args[1], args[2]);
    write(data, ['recovered','unchanged'].includes(data.status) ? 0 : data.status === 'inconclusive' ? 2 : 1);
  } else if (['next','stream'].includes(args[0]) && (args.length === 2 || args.length === 3)) {
    const value = args[2] ?? '4';
    if (!/^[1-9][0-9]{0,4}$/.test(value) || Number(value) > 65536) {
      throw Error('Use a batch size between 1 and 65536.');
    }
    if (args[0] === 'next') batch(read(args[1]), Number(value));
    else {
      const data = reviewStream(args[1],Number(value));
      write(data, data.status === 'match' ? 0 : data.status === 'mismatch' ? 1 : 2);
    }
  } else if (args.length===3 && args[0]==='plan') {
    const k=Number(args[1]), budget=Number(args[2]);
    if (![k,budget].every(Number.isSafeInteger)||k<1||k>16||budget<1||budget>65536)
      throw Error('Use 1..16 edits and 1..65536 observations.');
    console.log(budget_plan(k,budget));
  } else if (args.length===3 && args[0]==='expect') {
    const result=JSON.parse(expect_json(read(args[1]),read(args[2])));
    write(result, result.status==='verified'?0:result.status==='violated'?1:2);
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
  } else throw Error(usage);
} catch (error) {
  console.error(error.message);
  process.exitCode=2;
}
