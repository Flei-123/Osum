// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/segment_log.mjs -- append-only record log: the proposed on-disk layer of the timeline (docs/TIMELINE.md section 4).
//
// Record: magic(4) type(1) codec(1) reserved(2) stored(4) raw(4) sha256(32) payload(stored).
// A batch is one append that ends in a COMMIT record, followed by one fsync. Whatever follows the last commit is a torn write.
import fs from 'node:fs';
import zlib from 'node:zlib';
import { sha256 } from './chunker.mjs';

const MAGIC = 0x31524c54;
const HEADER = 48;
const CODEC_RAW = 0;
const CODEC_DEFLATE = 1;
// Below this gain the inflate time on a restore is not worth the octets saved.
const MIN_GAIN = 0.9;
export const CHUNK = 1;
export const VERSION = 2;
export const COMMIT = 3;
export const JUMP_BEGIN = 4;
export const JUMP_END = 5;

function encode(type, raw, compress) {
    let body = raw;
    let codec = CODEC_RAW;
    if (compress && raw.length > 512) {
        const packed = zlib.deflateRawSync(raw, { level: 1 });
        if (packed.length < raw.length * MIN_GAIN) { body = packed; codec = CODEC_DEFLATE; }
    }
    const head = Buffer.alloc(HEADER);
    head.writeUInt32LE(MAGIC, 0);
    head[4] = type;
    head[5] = codec;
    head.writeUInt32LE(body.length, 8);
    head.writeUInt32LE(raw.length, 12);
    sha256(raw).copy(head, 16);
    return [head, body];
}

export class SegmentLog {
    constructor(file, compress = true) {
        this.file = file;
        this.compress = compress;
        this.pending = [];
        this.written = 0;
        this.fsyncs = 0;
        this.fd = fs.openSync(file, fs.existsSync(file) ? 'r+' : 'w+');
        this.end = 0;
        this.queued = 0;
    }

    // Calls visit(type, payload, offset) for every record of every committed batch and drops a torn tail.
    recover(visit) {
        const size = fs.fstatSync(this.fd).size;
        const batch = [];
        let at = 0;
        let good = 0;
        for (let rec = this.readAt(at, size); rec; rec = this.readAt(at, size)) {
            at = rec.next;
            if (rec.type === COMMIT) {
                for (const r of batch.splice(0)) visit(r.type, r.raw, r.at);
                good = at;
            } else {
                batch.push(rec);
            }
        }
        if (good < size) { fs.ftruncateSync(this.fd, good); fs.fsyncSync(this.fd); }
        this.end = good;
    }

    readAt(at, size = this.end) {
        if (at + HEADER > size) return null;
        const head = Buffer.alloc(HEADER);
        fs.readSync(this.fd, head, 0, HEADER, at);
        const stored = head.readUInt32LE(8);
        if (head.readUInt32LE(0) !== MAGIC || at + HEADER + stored > size) return null;
        const body = Buffer.alloc(stored);
        fs.readSync(this.fd, body, 0, stored, at + HEADER);
        let raw;
        try { raw = head[5] === CODEC_DEFLATE ? zlib.inflateRawSync(body) : body; } catch { return null; }
        if (!sha256(raw).equals(head.subarray(16, HEADER))) return null;
        return { at, type: head[4], raw, next: at + HEADER + stored };
    }

    add(type, raw) {
        const offset = this.end + this.queued;
        const parts = encode(type, raw, this.compress);
        this.pending.push(...parts);
        this.queued += parts[0].length + parts[1].length;
        return offset;
    }

    commit() {
        this.add(COMMIT, Buffer.alloc(0));
        const blob = Buffer.concat(this.pending);
        fs.writeSync(this.fd, blob, 0, blob.length, this.end);
        fs.fdatasyncSync(this.fd);
        this.end += blob.length;
        this.written += blob.length;
        this.fsyncs += 1;
        this.pending = [];
        this.queued = 0;
    }

    close() { fs.closeSync(this.fd); }
}
