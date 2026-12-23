// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/chunker.mjs -- the two ways of cutting a file into deduplicated chunks that docs/TIMELINE.md compares.
import crypto from 'node:crypto';
import { rng } from './workload.mjs';

const FIXED = 4096;
const CDC_MIN = 4 * 1024;
const CDC_MAX = 64 * 1024;
const GEAR_SEED = 0x51f15e;

const gear = (() => {
    const next = rng(GEAR_SEED);
    return Uint32Array.from({ length: 256 }, () => (next(0x10000) << 16) | next(0x10000));
})();

export const sha256 = (buf) => crypto.createHash('sha256').update(buf).digest();

export function fixedChunks(buf) {
    const out = [];
    for (let at = 0; at < buf.length; at += FIXED) out.push(buf.subarray(at, at + FIXED));
    return out;
}

// Content-defined cuts: the boundary depends on the last 32 octets only, so an insertion moves one boundary and not all of them.
// The mask tests the HIGH bits because the gear hash shifts left: the low bits see only the newest octets.
export function cdcChunks(buf, averageBits = 14) {
    const mask = (((1 << averageBits) - 1) << (32 - averageBits)) >>> 0;
    const out = [];
    let start = 0;
    while (start < buf.length) {
        const end = Math.min(start + CDC_MAX, buf.length);
        let at = Math.min(start + CDC_MIN, end);
        let hash = 0;
        while (at < end) {
            hash = ((hash << 1) + gear[buf[at++]]) >>> 0;
            if ((hash & mask) === 0) break;
        }
        out.push(buf.subarray(start, at));
        start = at;
    }
    return out;
}
