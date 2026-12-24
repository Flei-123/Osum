// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/crash_test.mjs -- proves the write order of the log and of a jump: kill the process at EVERY step, reopen, compare.
//
// SIGKILL on the host keeps the page cache, so this proves the ORDER of the steps, not the disk. A torn append is simulated by
// cutting the log at sampled octets of the last batch. The real power cut test belongs to r2028 (QEMU, SIGKILL).
import assert from 'node:assert';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { sha256 } from './chunker.mjs';
import { jumpTo, resumeJump } from './jump.mjs';
import { listFiles, LogStore } from './stores.mjs';

const SELF = fileURLToPath(import.meta.url);
const TORN_SAMPLES = 120;

const fingerprint = (home) => listFiles(home).map((rel) => {
    const file = path.join(home, rel);
    return `${rel} ${(fs.statSync(file).mode & 0o777).toString(8)} ${sha256(fs.readFileSync(file)).toString('hex')}`;
}).join('\n');

function write(home, rel, text, mode = 0o644) {
    const file = path.join(home, rel);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, text);
    fs.chmodSync(file, mode);
}

function prepare(work) {
    const home = path.join(work, 'home');
    const store = new LogStore(home, path.join(work, 'store'));
    write(home, 'Report.txt', 'first draft\n'.repeat(4000));
    write(home, 'run.sh', '#!/bin/sh\n', 0o755);
    write(home, 'old/gone-later.txt', 'still here');
    store.save(listFiles(home), 1);
    const early = fingerprint(home);
    write(home, 'Report.txt', 'second draft\n'.repeat(5000));
    write(home, 'run.sh', '#!/bin/sh\nexit 1\n', 0o700);
    fs.rmSync(path.join(home, 'old/gone-later.txt'));
    write(home, 'new.txt', 'did not exist before');
    store.save(['Report.txt', 'run.sh', 'old/gone-later.txt', 'new.txt'], 2);
    // An edit that no version holds yet: the jump itself has to save it as part of "Now".
    write(home, 'Report.txt', 'unsaved third draft\n'.repeat(100));
    store.close();
    return { home, early, now: fingerprint(home) };
}

function childJump(work, killAt) {
    const store = new LogStore(path.join(work, 'home'), path.join(work, 'store'));
    let steps = 0;
    jumpTo(store, 1, ['Report.txt'], 3, () => { if (++steps === killAt) process.kill(process.pid, 'SIGKILL'); });
    console.log(steps);
}

const runChild = (work, killAt) => spawnSync(process.execPath, [SELF, 'child', work, String(killAt)], { encoding: 'utf8' });

function killAtEveryStep(root) {
    const dry = path.join(root, 'dry');
    prepare(dry);
    const total = Number(runChild(dry, 0).stdout);
    assert(total > 8, `the jump has too few steps to test: ${total}`);
    let resumed = 0;
    for (let killAt = 1; killAt <= total; killAt++) {
        const work = path.join(root, `kill${killAt}`);
        const { home, early, now } = prepare(work);
        assert.equal(runChild(work, killAt).signal, 'SIGKILL');
        const store = new LogStore(home, path.join(work, 'store'));
        const jumped = resumeJump(store) || fingerprint(home) === early;
        if (jumped) resumed += 1;
        assert.equal(fingerprint(home), jumped ? early : now, `mixed state after a kill at step ${killAt}`);
        assert(!listFiles(home).some((f) => f.endsWith('.timeline-tmp')) || !jumped, `temporary file left at step ${killAt}`);
        jumpTo(store, 3);
        assert.equal(fingerprint(home), now, `"Now" is not reachable after a kill at step ${killAt}`);
        store.close();
    }
    console.log(`ok   ${total} kill points: old or new state, never a mix, and "Now" came back bit-identical (${resumed} finished the jump)`);
}

function tornTail(root) {
    const work = path.join(root, 'torn');
    const { home } = prepare(work);
    const file = path.join(work, 'store', 'segment.0');
    let store = new LogStore(home, path.dirname(file));
    const goodEnd = store.log.end;
    const report = sha256(store.content(store.manifest(2).get('Report.txt')));
    store.save(['Report.txt'], 3);
    store.close();
    const whole = fs.readFileSync(file);
    for (let i = 0; i < TORN_SAMPLES; i++) {
        fs.writeFileSync(file, whole.subarray(0, goodEnd + Math.floor((whole.length - goodEnd - 1) * i / TORN_SAMPLES)));
        store = new LogStore(home, path.dirname(file));
        assert.equal(store.versions.length, 2);
        assert.equal(store.log.end, goodEnd);
        assert(sha256(store.content(store.manifest(2).get('Report.txt'))).equals(report));
        store.close();
    }
    console.log(`ok   ${TORN_SAMPLES} torn appends: the unfinished version is dropped, every older one is intact`);
}

function damagedChunk(root) {
    const work = path.join(root, 'damage');
    const { home } = prepare(work);
    const store = new LogStore(home, path.join(work, 'store'));
    const entry = store.manifest(1).get('Report.txt');
    const at = store.chunks.get(entry.chunks[0]) + 60;
    const octet = Buffer.alloc(1);
    fs.readSync(store.log.fd, octet, 0, 1, at);
    octet[0] ^= 1;
    fs.writeSync(store.log.fd, octet, 0, 1, at);
    assert.throws(() => store.content(entry), /damaged chunk/);
    store.close();
    console.log('ok   a flipped bit in a chunk is refused, not restored');
}

const [, , mode, work, killAt] = process.argv;
if (mode === 'child') {
    childJump(work, Number(killAt));
} else {
    if (!mode || fs.readdirSync(mode).length) throw new Error('usage: crash_test.mjs <empty work directory>');
    killAtEveryStep(mode);
    tornTail(mode);
    damagedChunk(mode);
}
