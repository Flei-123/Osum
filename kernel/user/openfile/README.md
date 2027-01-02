# kernel/user/openfile

Opening a file or address: `kernel/user/handler.fi` is the one entry point (Explorer, desktop, camera, `open`, portal).
`oftype` decides what an unlisted file is. When nothing can open a target, `handler` starts `/bin/openhelp`
(`kernel/user/openhelp.fi`), which says what is missing and offers "install and open" for Store apps.
Gate: `tools/openfile/run.sh`.
