# kernel/user/vaultprompt

The password form of `/bin/vaultprompt` (`kernel/user/vaultprompt.fi` holds argument parsing and the window loop).

- `secretform.fi`: `vaultprompt unlock <kind> <from> <secs>`; kinds as in `lib/vaultd/vdhooks.fi` (`ASK_*`).

Started by vaultd only (`kernel/user/vaultask.fi`). The typed password leaves on the inherited stdout, which vaultd
connects to a pipe; log lines go to stderr. It never appears in an argument or a log line.
Gates: `tools/vaultprompt/run.sh`, `tools/secretservice/qemu.sh`.
