// SPDX-License-Identifier: GPL-2.0-only
// tools/timeline/files_bench.mjs -- replays the assumed hour of work against every approach and prints the cost of each.
//
//     node files_bench.mjs <empty work directory> [approach-name-prefix]
import fs from 'node:fs';
import path from 'node:path';
import { Coalescer } from './coalesce.mjs';
import { jumpTo } from './jump.mjs';
import { APPROACHES, listFiles, LogStore } from './stores.mjs';
import { buildHome, HOUR_MS, workHour } from './workload.mjs';

const MIB = 1024 * 1024;
const mib = (n) => (n / MIB).toFixed(1);
const percentile = (sorted, p) => sorted[Math.min(sorted.length - 1, Math.floor(sorted.length * p))];
const cpuMs = (since) => { const c = process.cpuUsage(since); return (c.user + c.system) / 1000; };

function measureApproach(name, make, work) {
    const coalesced = name.startsWith('D');
    const home = path.join(work, 'home');
    const state = buildHome(home);
    const store = make(home, path.join(work, 'store'));
    const all = listFiles(home);
    let cpu = process.cpuUsage();
    store.save(all, 0);
    const base = { cpu: cpuMs(cpu), written: store.written, read: store.read, fsyncs: store.fsyncs };
    const wall = [];
    let appBytes = 0;
    let captureCpu = 0;
    const capture = (rels, t) => {
        cpu = process.cpuUsage();
        const start = performance.now();
        store.save(rels, t);
        wall.push(performance.now() - start);
        captureCpu += cpuMs(cpu);
    };
    const coalescer = new Coalescer(capture);
    for (const event of workHour(home, state)) {
        appBytes += event.run();
        if (coalesced) coalescer.changed(event.rel, fs.statSync(path.join(home, event.rel)).size, event.t);
        else capture([event.rel], event.t);
    }
    coalescer.flush();
    wall.sort((a, b) => a - b);
    console.log([name.padEnd(30), mib(base.written), mib(appBytes), mib(store.written - base.written), mib(store.read - base.read),
        store.fsyncs - base.fsyncs, (captureCpu / wall.length).toFixed(1), percentile(wall, 0.5).toFixed(1), percentile(wall, 0.95).toFixed(1)].join(' | '));
    return store;
}

function measureJumps(store) {
    const minutes = [5, 30, 60];
    const now = store.versions.length;
    for (const back of minutes) {
        const to = store.versions.findLastIndex((v) => v.t <= HOUR_MS - back * 60_000) + 1;
        for (const [label, target] of [['back', to], ['forward', now]]) {
            const start = performance.now();
            const { files } = jumpTo(store, target, [], HOUR_MS + 1);
            console.log(`jump ${label} ${back} min: ${files} files, ${(performance.now() - start).toFixed(0)} ms`);
        }
    }
    const start = performance.now();
    const again = new LogStore(store.root, path.dirname(store.log.file));
    console.log(`open the store (verify every record): ${(performance.now() - start).toFixed(0)} ms, ${again.versions.length} versions`);
    again.close();
}

const [, , work, prefix = ''] = process.argv;
if (!work || fs.readdirSync(work).length) throw new Error('usage: files_bench.mjs <empty work directory> [approach-name-prefix]');
console.log('approach | baseline MiB | app wrote MiB | store wrote MiB | store read MiB | fsyncs | cpu ms/save | median ms/save | p95 ms/save');
for (const [name, make] of Object.entries(APPROACHES)) {
    if (!name.startsWith(prefix)) continue;
    const dir = fs.mkdtempSync(path.join(work, 'run-'));
    const store = measureApproach(name, make, dir);
    if (name.startsWith('C ') || name.startsWith('D ')) measureJumps(store);
    if (store.close) store.close();
    fs.rmSync(dir, { recursive: true });
}
