// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/wasm_bench.mjs -- can a WASM app be rewound exactly? Same input after the jump must give the same frames.
//
//     node wasm_bench.mjs <app.wasm>... --font=<file.ttf>
import assert from 'node:assert';
import path from 'node:path';
import { deltaPages, WasmApp } from './wasm_app.mjs';

const MIB = 1024 * 1024;
const FIELD = ['click', 210, 236];
const PLUS = ['click', 243, 342];
// What to play before and after the snapshot, per example app of the Firn repo (examples/fui/<name>.fi, 420x620 window).
// No Backspace: it traps in notebook.wasm (repo build of 21.12.2026 and a fresh 0.1.5342 build), with or without a snapshot.
const SCRIPTS = {
    notebook: {
        before: [FIELD, ['text', 'milk and bread'], ['click', 200, 323], ['frame']],
        after: [FIELD, ['text', ' second line'], ['key', 'ArrowLeft'], ['click', 200, 349], ['click', 170, 280], ['key', 'Tab'],
            ['frame'], FIELD, ['text', 'abc'], ['frame']],
    },
    counter: { before: [PLUS, PLUS, ['frame']], after: [PLUS, ['frame'], PLUS, PLUS, ['click', 172, 342], ['frame']] },
};

function timed(fn) {
    const start = performance.now();
    const value = fn();
    return [value, performance.now() - start];
}

function checkApp(file, font) {
    const name = path.basename(file, '.wasm');
    const { before, after } = SCRIPTS[name];
    const app = new WasmApp(file, { font });
    const blank = app.snapshot();
    app.play(before);
    const [snap, takeMs] = timed(() => app.snapshot());
    const expected = app.play(after);
    assert(new Set(expected).size > 1, `${name}: the script changes nothing on screen, the test would prove nothing`);
    assert(app.globals.length > 0, `${name}: no mutable global found`);

    const unrestored = app.play(after);
    assert.notDeepEqual(unrestored, expected, `${name}: counter-proof failed, the frames repeat without a restore`);
    const [, backMs] = timed(() => app.restore(snap));
    assert.deepEqual(app.play(after), expected, `${name}: different frames after the jump`);

    // The jump back and forth: "Now" is taken, the past is visited, and "Now" continues as if nothing had happened.
    const now = app.snapshot();
    const future = app.play(before);
    app.restore(blank);
    app.play(after);
    app.restore(now);
    assert.deepEqual(app.play(before), future, `${name}: "Now" did not come back exactly`);

    const full = deltaPages(null, blank.memory);
    const [delta, deltaMs] = timed(() => deltaPages(snap.memory, now.memory));
    console.log([name, (snap.memory.length / MIB).toFixed(1), (full.packed / MIB).toFixed(2), delta.pages, (delta.packed / 1024).toFixed(0),
        takeMs.toFixed(1), deltaMs.toFixed(1), backMs.toFixed(1), `${expected.length} frames equal`].join(' | '));
}

const args = process.argv.slice(2);
const font = args.find((a) => a.startsWith('--font='))?.slice(7);
const apps = args.filter((a) => !a.startsWith('--'));
if (!font || !apps.length) throw new Error('usage: wasm_bench.mjs <app.wasm>... --font=<file.ttf>');
console.log('app | memory MiB | first snapshot MiB | pages changed | next snapshot KiB | copy ms | diff+deflate ms | restore ms | check');
for (const file of apps) checkApp(file, font);
