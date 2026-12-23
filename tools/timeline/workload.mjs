// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/workload.mjs -- the assumed hour of work, as a deterministic list of file saves (docs/TIMELINE.md section 7).
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';

const KIB = 1024;
const MIB = 1024 * KIB;
const MINUTE_MS = 60_000;
export const HOUR_MS = 60 * MINUTE_MS;
const DB_PAGE = 4 * KIB;
const WORDS = ('time year people way day thing world life hand part child eye place work week case point company number '
    + 'group problem fact report table window kernel driver value state write read open close return import let while').split(' ');

// xorshift32: the same seed must give the same tree on every machine, so Math.random is out.
export function rng(seed) {
    let s = seed >>> 0 || 1;
    return (limit) => {
        s ^= s << 13; s >>>= 0;
        s ^= s >>> 17;
        s ^= s << 5; s >>>= 0;
        return s % limit;
    };
}

function noise(seed, bytes) {
    const cipher = crypto.createCipheriv('aes-128-ctr', Buffer.alloc(16, seed & 0xff), Buffer.alloc(16, (seed >> 8) & 0xff));
    return cipher.update(Buffer.alloc(bytes));
}

function prose(rand, bytes) {
    const out = [];
    for (let n = 0; n < bytes;) {
        const word = WORDS[rand(WORDS.length)] + (rand(12) === 0 ? '.\n' : ' ');
        out.push(word);
        n += word.length;
    }
    return Buffer.from(out.join('')).subarray(0, bytes);
}

function insertAt(buf, pos, piece) {
    return Buffer.concat([buf.subarray(0, pos), piece, buf.subarray(pos)]);
}

// An office file is a ZIP: the edited text comes first and is deflated, so every save shifts the untouched pictures behind it.
function officeFile(text, media) {
    return Buffer.concat([zlib.deflateSync(text), media]);
}

function put(root, rel, data) {
    const file = path.join(root, rel);
    fs.mkdirSync(path.dirname(file), { recursive: true });
    fs.writeFileSync(file, data);
    return data.length;
}

export function buildHome(root, seed = 7) {
    const rand = rng(seed);
    for (let i = 0; i < 1200; i++) put(root, `Documents/archive/d${i % 40}/note${i}.txt`, prose(rand, 2 * KIB + rand(24 * KIB)));
    for (let i = 0; i < 24; i++) put(root, `Pictures/p${i}.jpg`, noise(1000 + i, 3 * MIB));
    const state = {
        report: prose(rand, 60 * KIB),
        slidesText: prose(rand, 200 * KIB),
        slidesMedia: noise(5, 1600 * KIB),
        code: Array.from({ length: 12 }, () => prose(rand, 8 * KIB + rand(32 * KIB))),
        image: Buffer.alloc(12 * MIB, 200),
        db: noise(9, 8 * MIB),
        kv: prose(rand, 40 * KIB),
    };
    put(root, 'Documents/Report.txt', state.report);
    put(root, 'Documents/Slides.docx', officeFile(state.slidesText, state.slidesMedia));
    state.code.forEach((c, i) => put(root, `Projects/app/src/m${i}.fi`, c));
    put(root, 'Pictures/poster.raw', state.image);
    put(root, 'Apps/mail/store.db', state.db);
    put(root, 'Apps/tasks/kv/board', state.kv);
    return state;
}

function spread(events, count, offsetMs, make) {
    for (let i = 0; i < count; i++) events.push({ t: Math.floor((i + 0.5) * HOUR_MS / count) + offsetMs, ...make(i) });
}

function savePoster(root, state, rand) {
    const row = 2048 * 3;
    const top = rand(1500) * row;
    for (let y = 0; y < 200; y++) noise(rand(60000), 600).copy(state.image, top + y * row + 900);
    return put(root, 'Pictures/poster.raw', state.image);
}

// A database commits by overwriting single pages in place; the file is never rewritten as a whole.
function commitDb(root, rand) {
    const fd = fs.openSync(path.join(root, 'Apps/mail/store.db'), 'r+');
    for (let i = 0; i < 6; i++) fs.writeSync(fd, noise(rand(60000), DB_PAGE), 0, DB_PAGE, rand(2048) * DB_PAGE);
    fs.closeSync(fd);
    return 6 * DB_PAGE;
}

// Every event: { t, rel, run() -> bytes the application itself wrote }.
export function workHour(root, state, seed = 11) {
    const rand = rng(seed);
    const events = [];
    spread(events, 30, 0, () => ({ rel: 'Documents/Report.txt', run() {
        state.report = insertAt(state.report, rand(state.report.length), prose(rand, 120));
        return put(root, this.rel, state.report);
    } }));
    spread(events, 12, 700, () => ({ rel: 'Documents/Slides.docx', run() {
        state.slidesText = insertAt(state.slidesText, rand(state.slidesText.length), prose(rand, 300));
        return put(root, this.rel, officeFile(state.slidesText, state.slidesMedia));
    } }));
    spread(events, 90, 1300, (i) => ({ rel: `Projects/app/src/m${i % 12}.fi`, run() {
        const c = i % 12;
        state.code[c] = insertAt(state.code[c], rand(state.code[c].length), prose(rand, 80));
        return put(root, this.rel, state.code[c]);
    } }));
    spread(events, 8, 1900, () => ({ rel: 'Pictures/poster.raw', run: () => savePoster(root, state, rand) }));
    spread(events, 60, 2300, () => ({ rel: 'Apps/mail/store.db', run: () => commitDb(root, rand) }));
    spread(events, 60, 2900, () => ({ rel: 'Apps/tasks/kv/board', run() {
        prose(rand, 200).copy(state.kv, rand(state.kv.length - 200));
        return put(root, this.rel, state.kv);
    } }));
    spread(events, 5, 3100, (i) => ({ rel: `Pictures/new${i}.jpg`, run() { return put(root, this.rel, noise(2000 + i, 3 * MIB)); } }));
    spread(events, 1, 3700, () => ({ rel: 'Downloads/setup.opk', run() { return put(root, this.rel, noise(3000, 25 * MIB)); } }));
    return events.sort((a, b) => a.t - b.t);
}
