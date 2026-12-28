// One command for CI and local review. Requires Node 20+, MoonBit and CPython.
import {spawnSync} from 'node:child_process';
function check(exe,...args){
  console.log('>',exe,...args);
  const r=spawnSync(exe,args,{stdio:'inherit',shell:false,timeout:180000,windowsHide:true});
  if(r.error)throw r.error;
  if(r.status!==0)throw Error(exe+' failed with status '+r.status);
}
const portable=process.argv.length===3 && process.argv[2]==='--portable';
if (process.argv.length!==2 && !portable) throw Error('Usage: node verify.mjs [--portable]');
check('moon','fmt','--check');
const targets=portable?['wasm-gc','js']:['wasm-gc','js','wasm','native'];
for(const target of targets)check('moon','test','--target',target);
check('moon','run','cmd/example','--target','wasm-gc');
check('moon','build','--target','js');
for(const file of ['crosscheck.mjs','verify-frontier.mjs','verify-proof.mjs','verify-next.mjs',
  'verify-examples.mjs','verify-cli.mjs','verify-artifacts.mjs','verify-streams.mjs','verify-effects.mjs',
  'verify-conditions.mjs','verify-expected.mjs'])
  check(process.execPath,file);
check(process.platform==='win32'?'python':'python3','-I','integration/cache.py');
console.log('PASS source acceptance checks');
