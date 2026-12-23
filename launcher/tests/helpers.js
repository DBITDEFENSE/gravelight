'use strict';
// Shared by the tests: a zip made in memory and a web server on this computer that serves it.
const http = require('node:http');
const zlib = require('node:zlib');

/** entries: [{ name, data, stored, crc (a wrong one), zip64 }]. */
function makeZip(entries) {
  const parts = []; const directory = [];
  let offset = 0;
  const put = (list, b) => { list.push(b); return b.length; };
  for (const e of entries) {
    const name = Buffer.from(e.name); const data = Buffer.from(e.data);
    const packed = e.stored ? data : zlib.deflateRawSync(data);
    const crc = e.crc != null ? e.crc : zlib.crc32(data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0); local.writeUInt16LE(20, 4); local.writeUInt16LE(e.stored ? 0 : 8, 8);
    local.writeUInt32LE(crc, 14); local.writeUInt32LE(packed.length, 18); local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(name.length, 26); local.writeUInt16LE(5, 28); // an extra field only the local header has
    const c = Buffer.alloc(46);
    c.writeUInt32LE(0x02014b50, 0); c.writeUInt16LE(e.stored ? 0 : 8, 10); c.writeUInt32LE(crc, 16);
    c.writeUInt32LE(e.zip64 ? 0xffffffff : packed.length, 20); c.writeUInt32LE(e.zip64 ? 0xffffffff : data.length, 24);
    c.writeUInt16LE(name.length, 28); c.writeUInt32LE(e.zip64 ? 0xffffffff : offset, 42);
    const extra = Buffer.alloc(e.zip64 ? 28 : 0);
    if (e.zip64) {
      extra.writeUInt16LE(1, 0); extra.writeUInt16LE(24, 2);
      [data.length, packed.length, offset].forEach((v, i) => extra.writeBigUInt64LE(BigInt(v), 4 + i * 8));
      c.writeUInt16LE(28, 30);
    }
    directory.push(c, name, extra);
    offset += put(parts, local) + put(parts, name) + put(parts, Buffer.alloc(5)) + put(parts, packed);
  }
  const dir = Buffer.concat(directory);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  const big = entries.some((e) => e.zip64);
  if (big) {
    const rec = Buffer.alloc(56); const loc = Buffer.alloc(20);
    rec.writeUInt32LE(0x06064b50, 0); rec.writeBigUInt64LE(BigInt(entries.length), 32); rec.writeBigUInt64LE(BigInt(dir.length), 40); rec.writeBigUInt64LE(BigInt(offset), 48);
    loc.writeUInt32LE(0x07064b50, 0); loc.writeBigUInt64LE(BigInt(offset + dir.length), 8);
    end.fill(0xff, 8, 20);
    return Buffer.concat([...parts, dir, rec, loc, end]);
  }
  end.writeUInt16LE(entries.length, 8); end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(dir.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...parts, dir, end]);
}

/**
 * Serves `files` ({ '/name': Buffer }). Resolves { url, files, opts, sent (bytes), requests, close }.
 * opts (may change while it runs): ranges false = no partial downloads; status = every answer; cut = connections that
 * break after `cutAt` bytes; slowMs = the pause between chunks.
 */
async function serve(files, opts = {}) {
  const s = { files, opts, sent: 0, requests: 0 };
  const server = http.createServer(async (req, res) => {
    s.requests++;
    const body = files[decodeURIComponent(new URL(req.url, 'http://x').pathname)];
    if (opts.status || !body) { res.writeHead(opts.status || 404).end(); return; }
    const m = opts.ranges === false ? null : /^bytes=(\d+)-(\d+)$/.exec(req.headers.range || '');
    const part = m ? body.subarray(Number(m[1]), Number(m[2]) + 1) : body;
    res.writeHead(m ? 206 : 200, { 'content-length': part.length, ...(m ? { 'content-range': `bytes ${m[1]}-${Number(m[1]) + part.length - 1}/${body.length}` } : {}) });
    for (let at = 0; at < part.length && !res.destroyed; at += 4096) {
      const chunk = part.subarray(at, at + 4096);
      if (opts.cut > 0 && at >= (opts.cutAt || 0) && part.length > 4096) { opts.cut--; res.destroy(); return; }
      s.sent += chunk.length;
      res.write(chunk);
      if (opts.slowMs) await new Promise((r) => setTimeout(r, opts.slowMs));
    }
    res.end();
  });
  await new Promise((r) => server.listen(0, '127.0.0.1', r));
  s.url = `http://127.0.0.1:${server.address().port}`;
  s.close = () => new Promise((r) => { server.closeAllConnections(); server.close(r); });
  return s;
}

module.exports = { makeZip, serve };
