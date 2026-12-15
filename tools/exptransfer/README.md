# tools/exptransfer — Explorer File Transfer Dialog Gate

Tests the Windows-style non-blocking Explorer file transfer progress dialog (`lib/transfer/*`,
`kernel/user/filejob.fi`, `kernel/user/uikit/uitransfer.fi`, `kernel/user/explorer/exptransfer*.fi`).

## Coverage
1. **Host unit tests** (`test_job.fi`): progress monotonicity, 56-sample throughput ring buffer,
   EMA rate & ETA calculation, pause/resume without rate collapse, cancel, multi-job stacking,
   and DE/EN locale formatting.
2. **QEMU visual & functional runs**:
   - 100% Light (DE): expanded 84% graph, collapsed details (`v Mehr Details`), paused state (`▶`).
   - 100% Dark (DE): expanded, collapsed, paused.
   - 150% Light (DE, EDID 293×165) & 150% Dark (EN, paused).
   - 200% Light (DE, `uiscale=2`) & 200% Dark (EN, 2 stacked concurrent jobs).
   - Real Explorer file copy of a seeded directory tree via `filejob` (`explorer: xfer done`).
3. **Counter-probe**: mutating `uitransfer.fi` to omit the green curve fill turns the pixel gate red.

## Usage
```bash
/root/jarvis/bin/heavy bash tools/exptransfer/run.sh
EXPTRANSFER_SHOTS=/tmp/xfer-shots /root/jarvis/bin/heavy bash tools/exptransfer/run.sh
```
