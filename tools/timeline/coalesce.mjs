// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/coalesce.mjs -- how often a file that keeps changing is captured (docs/TIMELINE.md section 3).
const MIB = 1024 * 1024;
const LARGE = 4 * MIB;
const GAP_SMALL_MS = 60_000;
const GAP_LARGE_MS = 5 * 60_000;

// The first change is captured at once; further ones wait until the gap has passed, and the last one is never lost.
export class Coalescer {
    constructor(capture) {
        this.capture = capture;
        this.last = new Map();
        this.due = new Map();
    }

    changed(rel, size, t) {
        this.flush(t);
        const ready = (this.last.get(rel) ?? -Infinity) + (size >= LARGE ? GAP_LARGE_MS : GAP_SMALL_MS);
        if (t < ready) { this.due.set(rel, ready); return; }
        this.run([rel], t);
    }

    flush(t = Infinity) {
        const ready = [...this.due].filter(([, at]) => at <= t).map(([rel]) => rel);
        if (ready.length) this.run(ready, t);
    }

    run(rels, t) {
        for (const rel of rels) { this.due.delete(rel); this.last.set(rel, t); }
        this.capture(rels, t);
    }
}
