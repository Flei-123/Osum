# tools/exptransfer — Explorer File Transfer Dialog Gate

Tests the Windows-style non-blocking Explorer file transfer progress dialog (`lib/transfer/*`,
`kernel/user/filejob.fi`, `kernel/user/uikit/uitransfer.fi`, `kernel/user/explorer/exptransfer*.fi`).

## Coverage
1. **Host unit tests** (`test_job.fi`): progress monotonicity, 56-sample throughput ring buffer,
   EMA rate & ETA calculation, pause/resume without rate collapse, cancel, multi-job stacking,
   DE/EN locale formatting, and the copy/move speed line (`<bytes>/s, <items>/s`; delete shows items/s only).
2. **QEMU visual & functional runs**:
   - 100% Light (DE): expanded 84% graph, collapsed details (`v Mehr Details`), paused state (`▶`).
   - 100% Dark (DE): expanded, collapsed, paused.
   - 150% Light (DE, EDID 293×165) & 150% Dark (EN, paused).
   - 200% Light (DE, `uiscale=2`) & 200% Dark (EN, 2 stacked concurrent jobs).
   - Real Explorer jobs on a seeded tree (`/xfersrc/pack`, 6 files) in `real_cases.sh`: copy, move (Ctrl+X, Ctrl+V),
     delete to the recycle bin (Delete) and permanent delete (Shift+Delete). Each case checks `explorer: xfer done items=N rc=0`
     and then the guest DISK IMAGE (`mkfs.sh list`), so a job that reports success without touching the disk is caught.
     Not gated yet: cancel mid-job and the conflict dialog (that path runs through `expakt.paste`, not `filejob`).
3. **Counter-probes**: mutating `uitransfer.fi` to omit the green curve fill turns the pixel gate red; a mutant tree
   (cut behaves as copy, trash reports success without moving, delete skips `rmdir`) must leave the damage the disk checks look for.

## Usage
```bash
/root/jarvis/bin/heavy bash tools/exptransfer/run.sh
EXPTRANSFER_SHOTS=/tmp/xfer-shots /root/jarvis/bin/heavy bash tools/exptransfer/run.sh
EXPTRANSFER_NOMUT=1 /root/jarvis/bin/heavy bash tools/exptransfer/run.sh   # skip the counter-probes (faster)
```
