import {strict as assert} from 'node:assert';
import {writeFileSync, mkdtempSync, linkSync} from 'node:fs';
import {join} from 'node:path';
import {tmpdir} from 'node:os';
import {spawnSync} from 'node:child_process';
import {checkFiles} from './artifacts.mjs';

const dir=mkdtempSync(join(tmpdir(),'recheck-private-'));
const names=['base','incremental','clean-a','clean-b'].map(x=>join(dir,x+' 输出.bin'));
const write = (...values)=>values.forEach((value,i)=>writeFileSync(names[i],value));
function verify(status,code, paths=names) {
  const proc=spawnSync(process.execPath,['cli.mjs','files',...paths],{encoding:'utf8',timeout:15000});
  assert.equal(proc.status,code,proc.stderr);
  assert.equal(proc.stderr,'');
  const result=JSON.parse(proc.stdout);
  assert.equal(result.status,status);
  assert.equal(result.schema,'recheck/files-v1');
  assert.doesNotMatch(proc.stdout,/recheck-private|输出|private-content/i);
  return result;
}
for(const [pattern,status,exit] of [
  ['0000','match',0],['0111','match',0],['0011','stale-suspect',1],
  ['0100','diverged',1],['0122','diverged',1],['0001','unstable',2],
]) {
  write(...[...pattern].map(x=>'private-content-'+x));
  const result=verify(status,exit);
  assert.equal(result.baseline_equal, pattern[0]===pattern[1]);
  assert.equal(result.references_agree,pattern[2]===pattern[3]);
}
write('','','','');
assert.equal(checkFiles(names).status,'match');
write('', 'x', 'y', 'y');
assert.equal(checkFiles(names).status,'diverged');
const block = Buffer.alloc(131073, 0xff);
for (const offset of [0,65535,65536,131071,131072]) {
  const changed = Buffer.from(block);
  changed[offset]=0;
  write(block,block,changed,changed);
  assert.equal(checkFiles(names).status,'stale-suspect');
  write(block,changed,changed,block);
  assert.equal(checkFiles(names).status,'unstable');
}
write(block,block,block.subarray(0,-1),block.subarray(0,-1));
assert.equal(checkFiles(names).status,'stale-suspect');
const alias=join(dir,'other-name.bin');
linkSync(names[2],alias);
for (const file of [names[2],alias,dir,join(dir,'missing')]) {
  verify('invalid-files',2,[...names.slice(0,3),file]);
}
verify('invalid-files',2,names.slice(1));
console.log('PASS artifact CLI: raw bytes, empty outputs, late differences, alias rejection and redaction');
