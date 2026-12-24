// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/wasm_app.mjs -- a headless fUi WASM app whose complete state can be taken and put back.
//
// Same imports as tools/wasm/apphost.mjs of the Firn repo, plus: a clock the snapshot owns, and access to the globals and the
// table, which the module does not export. wasmhost needs no such trick, it holds both in `wrt.Instanz`.
import fs from 'node:fs';
import zlib from 'node:zlib';
import { sha256 } from './chunker.mjs';
import { rng } from './workload.mjs';

export const PAGE = 4096;
const FRAME_MS = 16;
const CLOCK_READ_NS = 1000n;
const SECTION = { table: 4, global: 6, export: 7 };
const KIND = { table: 1, global: 3 };

function readLeb(buf, at) {
    let value = 0;
    for (let shift = 0; ; shift += 7) {
        const octet = buf[at++];
        value += (octet & 0x7f) * 2 ** shift;
        if (octet < 0x80) return [value, at];
    }
}

function leb(value) {
    const out = [];
    do { out.push((value & 0x7f) | (value > 0x7f ? 0x80 : 0)); value >>>= 7; } while (value);
    return Buffer.from(out);
}

// Appends `state_g<i>` / `state_t<i>` to the export section, so that JavaScript can reach every global and table.
export function exposeState(wasm) {
    const parts = [wasm.subarray(0, 8)];
    const counts = { [SECTION.table]: 0, [SECTION.global]: 0 };
    for (let at = 8; at < wasm.length;) {
        const id = wasm[at];
        const [size, body] = readLeb(wasm, at + 1);
        const section = wasm.subarray(body, body + size);
        if (id in counts) [counts[id]] = readLeb(section, 0);
        parts.push(id === SECTION.export ? extendExports(section, counts) : wasm.subarray(at, body + size));
        at = body + size;
    }
    return Buffer.concat(parts);
}

function extendExports(section, counts) {
    const [have, rest] = readLeb(section, 0);
    const extra = [];
    for (const [kind, letter, n] of [[KIND.global, 'g', counts[SECTION.global]], [KIND.table, 't', counts[SECTION.table]]]) {
        for (let i = 0; i < n; i++) {
            const name = Buffer.from(`state_${letter}${i}`);
            extra.push(Buffer.concat([leb(name.length), name, Buffer.from([kind]), leb(i)]));
        }
    }
    const body = Buffer.concat([leb(have + extra.length), section.subarray(rest), ...extra]);
    return Buffer.concat([Buffer.from([SECTION.export]), leb(body.length), body]);
}

function isMutable(global) {
    try { global.value = global.value; return true; } catch { return false; }
}

export class WasmApp {
    constructor(file, { size = [420, 620], font } = {}) {
        this.module = new WebAssembly.Module(exposeState(fs.readFileSync(file)));
        this.kv = new Map();
        this.clockNs = 0n;
        this.random = rng(99);
        this.frames = [];
        this.spawn();
        try { this.x._start(); } catch (e) { if (e.message !== 'app exit') throw e; }
        const ttf = fs.readFileSync(font);
        const p = this.x.firn_web_alloc(ttf.length);
        this.view(p, ttf.length).set(ttf);
        this.x.firn_web_font(p, ttf.length);
        this.x.firn_web_resize(size[0], size[1], 1000, 0);
        this.tick();
    }

    // A fresh instance, as after an app restart: nothing of the old one survives except what restore() puts back.
    spawn() {
        const instance = new WebAssembly.Instance(this.module, { firn: this.firnImports(), env: this.webImports() });
        this.x = instance.exports;
        const state = Object.keys(this.x).filter((name) => name.startsWith('state_'));
        this.globals = state.filter((name) => name[6] === 'g' && isMutable(this.x[name]));
        this.tables = state.filter((name) => name[6] === 't');
        this.functionIndex = new Map();
        for (const name of this.tables) for (let i = 0; i < this.x[name].length; i++) this.functionIndex.set(this.x[name].get(i), [name, i]);
    }

    view(p, n) { return new Uint8Array(this.x.memory.buffer, p >>> 0, n >>> 0); }

    firnImports() {
        return {
            write: (fd, p, n) => n,
            read: () => 0,
            exit() { throw new Error('app exit'); },
            // Every reading advances the clock: an app that waits for time to pass would never return from a frozen one.
            clock_ns: () => { this.clockNs += CLOCK_READ_NS; return this.clockNs; },
            random: (p, n) => { const v = this.view(p, n); for (let i = 0; i < n; i++) v[i] = this.random(256); return n; },
            sleep_ns: () => 0,
        };
    }

    webImports() {
        const present = (px, w, h) => this.frames.push(sha256(this.view(px, w * h * 4)).toString('hex'));
        const known = {
            firn_web_present: present,
            firn_web_present_rect: present,
            firn_web_store_get: (kp, kn, p, cap) => {
                const value = this.kv.get(Buffer.from(this.view(kp, kn)).toString());
                if (!value) return 0;
                const n = Math.min(value.length, cap);
                this.view(p, n).set(value.subarray(0, n));
                return n;
            },
            firn_web_store_set: (kp, kn, p, n) => { this.kv.set(Buffer.from(this.view(kp, kn)).toString(), Buffer.from(this.view(p, n))); },
        };
        // Everything else answers 0, and firn_gl_init = 0 makes the app draw in software.
        return new Proxy(known, { get: (t, name) => t[name] || (() => 0), has: () => true });
    }

    tick() {
        this.clockNs += BigInt(FRAME_MS) * 1_000_000n;
        this.x.firn_web_frame(Number(this.clockNs / 1_000_000n));
    }

    put(text) {
        const bytes = Buffer.from(text);
        const p = this.x.firn_web_scratch();
        this.view(p, bytes.length).set(bytes);
        return [p, bytes.length];
    }

    // Plays an input script and returns the hashes of the frames it produced.
    play(script) {
        this.frames = [];
        for (const [name, a, b] of script) {
            if (name === 'click') for (const [kind, down] of [[0, 0], [1, 1], [2, 0]]) this.x.firn_web_pointer(kind, a, b, down);
            if (name === 'wheel') this.x.firn_web_wheel(0, a, 0);
            if (name === 'text') this.x.firn_web_text(...this.put(a));
            if (name === 'key') for (const down of [1, 0]) this.x.firn_web_key(down, ...this.put(a), 0);
            this.tick();
        }
        return this.frames;
    }

    // Only called between two events: the WASM and host stacks are empty then, which is why neither is part of the state.
    snapshot() {
        return {
            memory: Buffer.from(this.view(0, this.x.memory.buffer.byteLength)),
            globals: this.globals.map((name) => this.x[name].value),
            tables: this.tables.map((name) => Array.from({ length: this.x[name].length }, (_, i) => this.functionIndex.get(this.x[name].get(i)))),
            kv: new Map(this.kv),
            clockNs: this.clockNs,
        };
    }

    restore(snap) {
        this.spawn();
        const have = this.x.memory.buffer.byteLength;
        if (snap.memory.length > have) this.x.memory.grow((snap.memory.length - have) / 65536);
        this.view(0, snap.memory.length).set(snap.memory);
        const first = Object.fromEntries(this.tables.map((name) => [name, Array.from({ length: this.x[name].length }, (_, i) => this.x[name].get(i))]));
        this.globals.forEach((name, i) => { this.x[name].value = snap.globals[i]; });
        this.tables.forEach((name, t) => snap.tables[t].forEach((ref, i) => this.x[name].set(i, ref ? first[ref[0]][ref[1]] : null)));
        this.kv = new Map(snap.kv);
        this.clockNs = snap.clockNs;
    }
}

// The pages of `next` that differ from `last`, packed the way the log would store them.
export function deltaPages(last, next) {
    const pages = [];
    for (let at = 0; at < next.length; at += PAGE) {
        const page = next.subarray(at, at + PAGE);
        if (last && at < last.length ? page.equals(last.subarray(at, at + PAGE)) : page.every((octet) => octet === 0)) continue;
        pages.push(page);
    }
    const raw = Buffer.concat(pages);
    return { pages: pages.length, raw: raw.length, packed: zlib.deflateRawSync(raw, { level: 1 }).length };
}
