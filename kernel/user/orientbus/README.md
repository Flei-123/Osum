# orientbus

Action broker (`/bin/orientbus`): parks critical calls, shows them in the trusted system dialog, applies the answer.

- `observe.fi` serve loop, `confirm`/`reject`, trusted-dialog poll (`trusted_poll`, `trusted_apply`).
- `obanswer.fi` remembers how a parked call ended (Yes / No / expired) so a window polling `confirm <no>` after the dialog was answered learns the outcome (`answered_yes`, `answered_no`, `expired`) instead of `no_such_request`.
- `obops.fi`, `obstate.fi`, `obbase.fi` helpers, tables and constants.
- Tests/gates: `tools/store/run.sh` (window part: Yes, No, time-out), `tools/trustdlg/run.sh`, `tools/actionbus/`.
