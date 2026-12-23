// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/stores.mjs -- the approaches under test. All share one interface:
//   save(changedPaths, t) -> version number      written, read, fsyncs: counters in octets / calls
import fs from 'node:fs';
import path from 'node:path';
import { cdcChunks, fixedChunks, sha256 } from './chunker.mjs';
import { CHUNK, JUMP_BEGIN, JUMP_END, SegmentLog, VERSION } from './segment_log.mjs';

export function listFiles(root, rel = '') {
    const out = [];
    for (const e of fs.readdirSync(path.join(root, rel), { withFileTypes: true })) {
        const p = rel ? `${rel}/${e.name}` : e.name;
        if (e.isDirectory()) out.push(...listFiles(root, p)); else out.push(p);
    }
    return out.sort();
}

function writeSynced(file, data, flags = 'w') {
    const fd = fs.openSync(file, flags);
    fs.writeSync(fd, data);
    fs.fdatasyncSync(fd);
    fs.closeSync(fd);
}

// Approach A: today's bstore format, driven on every save. It has no change list, so it walks and hashes the whole home,
// and every snapshot is a complete text listing that is written twice (T-<name>, then copied to S-<name>).
export class BackupStyleStore {
    constructor(root, dir) {
        Object.assign(this, { root, dir, written: 0, read: 0, fsyncs: 0, versions: 0 });
        fs.mkdirSync(dir, { recursive: true });
    }

    // bstore is a one-shot program: it parses the text INDEX again on every run.
    loadIndex() {
        const file = path.join(this.dir, 'INDEX');
        if (!fs.existsSync(file)) return new Set();
        const text = fs.readFileSync(file, 'latin1');
        this.read += text.length;
        return new Set(text.split('\n').filter(Boolean).map((line) => line.slice(0, 64)));
    }

    append(name, data, flags) {
        if (!data.length) return;
        writeSynced(path.join(this.dir, name), data, flags);
        this.written += data.length;
        this.fsyncs += 1;
    }

    save() {
        const known = this.loadIndex();
        const fresh = [];
        const index = [];
        const listing = ['backup2 4096'];
        for (const rel of listFiles(this.root)) {
            const data = fs.readFileSync(path.join(this.root, rel));
            this.read += data.length;
            const names = fixedChunks(data).map((chunk) => {
                const name = sha256(chunk).toString('hex');
                if (!known.has(name)) { known.add(name); fresh.push(chunk); index.push(`${name}\t0\t${chunk.length}\n`); }
                return name;
            });
            listing.push(`/${rel}\t100644\tp\t${data.length}\t${names.join(',')}`);
        }
        const snapshot = Buffer.from(`${listing.join('\n')}\nend\n`);
        const name = String(++this.versions);
        this.append(`T-${name}`, snapshot, 'w');
        this.append('PACK', Buffer.concat(fresh), 'a');
        this.append('INDEX', Buffer.from(index.join('')), 'a');
        this.append(`S-${name}`, snapshot, 'w');
        fs.unlinkSync(path.join(this.dir, `T-${name}`));
        return this.versions;
    }
}

// The naive control: a complete copy of the file per save.
export class CopyStore {
    constructor(root, dir) {
        Object.assign(this, { root, dir, written: 0, read: 0, fsyncs: 0, versions: 0 });
        fs.mkdirSync(dir, { recursive: true });
    }

    save(changed) {
        this.versions += 1;
        for (const rel of changed) {
            const data = fs.readFileSync(path.join(this.root, rel));
            this.read += data.length;
            writeSynced(path.join(this.dir, `${this.versions}-${rel.replaceAll('/', '_')}`), data);
            this.written += data.length;
            this.fsyncs += 1;
        }
        return this.versions;
    }
}

// Approaches B and C: only the files named by the change event are read; chunks and the version record go into one log append.
export class LogStore {
    constructor(root, dir, { chunker = cdcChunks, compress = true } = {}) {
        fs.mkdirSync(dir, { recursive: true });
        Object.assign(this, { root, chunker, read: 0, chunks: new Map(), versions: [], head: new Map(), unfinishedJump: null });
        this.log = new SegmentLog(path.join(dir, 'segment.0'), compress);
        this.log.recover((type, raw, at) => this.replay(type, raw, at));
    }

    get written() { return this.log.written; }

    get fsyncs() { return this.log.fsyncs; }

    replay(type, raw, at) {
        if (type === CHUNK) this.chunks.set(sha256(raw).toString('hex'), at);
        if (type === VERSION) this.apply(JSON.parse(raw));
        if (type === JUMP_BEGIN) this.unfinishedJump = JSON.parse(raw);
        if (type === JUMP_END) this.unfinishedJump = null;
    }

    apply(version) {
        this.versions.push(version);
        for (const c of version.changes) {
            if (c.chunks) this.head.set(c.path, c); else this.head.delete(c.path);
        }
    }

    capture(rel) {
        const file = path.join(this.root, rel);
        if (!fs.existsSync(file)) return { path: rel };
        const data = fs.readFileSync(file);
        this.read += data.length;
        const chunks = this.chunker(data).map((chunk) => {
            const name = sha256(chunk).toString('hex');
            if (!this.chunks.has(name)) this.chunks.set(name, this.log.add(CHUNK, chunk));
            return name;
        });
        return { path: rel, mode: fs.statSync(file).mode & 0o7777, size: data.length, chunks };
    }

    save(changed, t = 0) {
        const changes = changed.map((rel) => this.capture(rel));
        const version = { t, changes };
        this.log.add(VERSION, Buffer.from(JSON.stringify(version)));
        this.log.commit();
        this.apply(version);
        return this.versions.length;
    }

    // The state of every covered file as of version `number` (1-based).
    manifest(number) {
        const state = new Map();
        for (const version of this.versions.slice(0, number)) {
            for (const c of version.changes) {
                if (c.chunks) state.set(c.path, c); else state.delete(c.path);
            }
        }
        return state;
    }

    content(entry) {
        return Buffer.concat(entry.chunks.map((name) => {
            const rec = this.log.readAt(this.chunks.get(name));
            if (!rec) throw new Error(`damaged chunk ${name}`);
            return rec.raw;
        }));
    }

    mark(type, body) {
        this.log.add(type, Buffer.from(JSON.stringify(body)));
        this.log.commit();
    }

    close() { this.log.close(); }
}

export const APPROACHES = {
    'copy per save (control)': (root, dir) => new CopyStore(root, dir),
    'A backup format, whole walk': (root, dir) => new BackupStyleStore(root, dir),
    'B event, fixed 4K, raw': (root, dir) => new LogStore(root, dir, { chunker: fixedChunks, compress: false }),
    'B2 event, fixed 4K, deflate': (root, dir) => new LogStore(root, dir, { chunker: fixedChunks }),
    'C event, CDC 16K, deflate': (root, dir) => new LogStore(root, dir),
    'C2 event, CDC 8K, deflate': (root, dir) => new LogStore(root, dir, { chunker: (b) => cdcChunks(b, 13) }),
    'D = C2 + coalescing': (root, dir) => new LogStore(root, dir, { chunker: (b) => cdcChunks(b, 13) }),
};
