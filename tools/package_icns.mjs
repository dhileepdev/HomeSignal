import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const [source, destination] = process.argv.slice(2);
if (!source || !destination) {
  throw new Error('Usage: node tools/package_icns.mjs <1024px-mark.png> <AppIcon.icns>');
}

const entries = [
  ['icp4', 16], ['icp5', 32], ['icp6', 64], ['ic07', 128],
  ['ic08', 256], ['ic09', 512], ['ic10', 1024],
];
const scratch = mkdtempSync(join(tmpdir(), 'homesignal-icon-'));
try {
  const chunks = entries.map(([type, size]) => {
    const path = join(scratch, `${type}.png`);
    execFileSync('sips', ['-s', 'format', 'png', '-z', String(size), String(size), source, '--out', path], { stdio: 'ignore' });
    const png = readFileSync(path);
    const chunk = Buffer.alloc(8 + png.length);
    chunk.write(type, 0, 4, 'ascii');
    chunk.writeUInt32BE(chunk.length, 4);
    png.copy(chunk, 8);
    return chunk;
  });
  const body = Buffer.concat(chunks);
  const header = Buffer.alloc(8);
  header.write('icns', 0, 4, 'ascii');
  header.writeUInt32BE(header.length + body.length, 4);
  writeFileSync(destination, Buffer.concat([header, body]));
} finally {
  rmSync(scratch, { recursive: true, force: true });
}

console.log(`wrote ${destination} with ${entries.length} PNG representations`);
