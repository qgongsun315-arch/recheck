// Compare four explicit paths. No paths are taken from JSON or executed.
import {closeSync, constants, fstatSync, lstatSync, openSync, readSync} from 'node:fs';
import {classify} from './_build/js/debug/build/recheck.js';

const CHUNK = 64 * 1024;
const unchanged = (a,b) => b.isFile() && ['dev','ino','size','mtimeNs','ctimeNs']
  .every(k => a[k] === b[k]);
function requireFile(ok) {
  if (!ok) throw Error('unavailable');
}
function fill(fd, bytes, size) {
  let offset = 0;
  while (offset < size) {
    const count = readSync(fd, bytes, offset, size-offset, null);
    requireFile(count > 0);
    offset += count;
  }
}

// Each pair is compared directly. Never trust file names, sizes or mtimes
// alone to establish equality. Read each file once using bounded buffers.
export function checkFiles(paths) {
  const fds = [];
  try {
    requireFile(paths.length === 4);
    const stats = paths.map(name => lstatSync(name,{bigint:true}));
    requireFile(stats.every(s => s.isFile() && s.ino !== 0n));
    requireFile(new Set(stats.map(s => [s.dev, s.ino].join('/'))).size === 4);
    paths.forEach((name,i) => {
      const fd = openSync(name, constants.O_RDONLY | constants.O_NONBLOCK | constants.O_NOFOLLOW);
      fds.push(fd);
      requireFile(unchanged(stats[i],fstatSync(fd,{bigint:true})));
    });
    const blocks = paths.map(()=>Buffer.alloc(CHUNK));
    const sizes = stats.map(s=>Number(s.size));
    requireFile(sizes.every(Number.isSafeInteger));
    const pairs = [[0,1],[1,2],[2,3]];
    const equal = pairs.map(([a,b])=>sizes[a]===sizes[b]);
    const end = Math.max(...sizes);
    for (let start=0; start<end; start+=CHUNK) {
      for (let i=0; i<4; i++) {
        if (start<sizes[i]) fill(fds[i], blocks[i], Math.min(CHUNK,sizes[i]-start));
      }
      for (let j=0; j<pairs.length; j++) {
        const [a,b]=pairs[j];
        if (!equal[j] || start>=sizes[a]) continue;
        const n=Math.min(CHUNK,sizes[a]-start);
        equal[j]=blocks[a].subarray(0,n).equals(blocks[b].subarray(0,n));
      }
    }
    paths.forEach((name,i) => {
      requireFile(unchanged(stats[i],fstatSync(fds[i],{bigint:true})));
      requireFile(unchanged(stats[i],lstatSync(name,{bigint:true})));
    });
    const [sameAsBase,sameAsClean,stable]=equal;
    // Only the three equivalence tests used by classify are required.
    const inc='incremental', a=sameAsClean ? inc : 'reference';
    const status=classify(sameAsBase ? inc : 'baseline', inc, a, stable ? a : 'other');
    return {schema:'recheck/files-v1', status, baseline_equal:sameAsBase, references_agree:stable};
  } catch {
    // OS errors can contain the entire private path. Keep diagnostic output portable.
    return {schema:'recheck/files-v1', status:'invalid-files',
      reason:'Supply four distinct, stable regular files from successful runs.'};
  } finally {
    for (const fd of fds) closeSync(fd);
  }
}
