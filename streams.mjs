// No shell execution, no file paths in JSON. Decode one bounded UTF-8 line
// at a time, including where a multi-byte character spans two disk reads.
import {closeSync, fstatSync, lstatSync, openSync, readSync, constants} from 'node:fs';
import {
  begin_rows, append_row, finish_rows,
  begin_pair, append_pair, finish_pair,
} from './_build/js/debug/build/recheck.js';

const MAX_LINE = 8 * 1024 * 1024;
const MAX_TOTAL = 256 * 1024 * 1024;
function requireOk(value) {
  if (!value) throw Error('Invalid stream');
}
function* records(path) {
  const file = lstatSync(path,{bigint:true});
  const check = s => s.isFile() && ['dev','ino','size','mtimeNs','ctimeNs']
    .every(k=>s[k]===file[k]);
  requireOk(file.isFile() && file.size>0n && file.size<=BigInt(MAX_TOTAL));
  const fd = openSync(path, constants.O_RDONLY | constants.O_NONBLOCK | constants.O_NOFOLLOW);
  try {
    requireOk(check(fstatSync(fd,{bigint:true})));
    const decoder = new TextDecoder('utf-8',{fatal:true,ignoreBOM:true});
    let chunks=[], bytes=0, remaining=Number(file.size), records=0;
    function take() {
      requireOk(bytes>0 && ++records<=65536);
      const raw=chunks.length===1 ? chunks[0] : Buffer.concat(chunks,bytes);
      chunks=[]; bytes=0;
      let text=decoder.decode(raw);
      if (records===1 && text.startsWith('\uFEFF')) text=text.slice(1);
      if (text.endsWith('\r')) text=text.slice(0,-1);
      requireOk(text.length>0);
      return text;
    }
    while (remaining>0) {
      const block=Buffer.allocUnsafe(Math.min(65536,remaining));
      const n=readSync(fd,block,0,block.length,null);
      requireOk(n>0);
      remaining-=n;
      const data=block.subarray(0,n);
      let offset=0;
      while (offset<n) {
        const sep=data.indexOf(10,offset);
        const end=sep===-1?n:sep;
        if (end>offset) chunks.push(data.subarray(offset,end));
        bytes+=end-offset;
        requireOk(bytes<=MAX_LINE);
        if (sep!==-1) yield take();
        offset=end+1;
      }
    }
    if (bytes) yield take();
    requireOk(records>0 && check(fstatSync(fd,{bigint:true})) && check(lstatSync(path,{bigint:true})));
  } finally {
    closeSync(fd);
  }
}

export function reviewStream(file,limit) {
  try {
    let reader;
    for(const row of records(file)) {
      if (!reader) reader=begin_rows(row);
      else requireOk(append_row(reader,row));
    }
    return JSON.parse(finish_rows(reader,limit));
  } catch {
    return {status:'invalid-evidence'};
  }
}
export function compareStreams(left,right) {
  const a=records(left), b=records(right);
  try {
    let pair;
    while(true) {
      const before=a.next(), after=b.next();
      requireOk(before.done===after.done);
      if (before.done) break;
      if (!pair) pair=begin_pair(before.value,after.value);
      else if (!append_pair(pair,before.value,after.value)) break;
    }
    return JSON.parse(finish_pair(pair));
  } catch {
    return {status:'inconclusive', reason:'stream', compared:0, recovered:[], regressed:[], remaining:[]};
  } finally {
    a.return();
    b.return();
  }
}
