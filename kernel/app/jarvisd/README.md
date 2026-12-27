# jarvisd

Bridge helper on the device: signs in to the bridge server over https (one TCP+TLS connection per wire word), polls for jobs, runs them and posts the results.

- Entry point: `kernel/app/jarvisd.fi` (`main`), session loop in `jdloop.fi`, wire/HTTP and job execution in `jdcmd.fi`.
- Reconnect, backoff and request retry rules: `jdrecon.fi`, `jdheal.fi`, `jdretry.fi` (see `docs/BRIDGE.md`, section "Reconnect behaviour").
- Live picture: `jdstream.fi` (child process with its own WebSocket), `jdscreen.fi` (screen buffer), `jdrate.fi` (bitrate); protocol in `docs/BRIDGE.md`, section "Live picture", gate `tools/livepicture/run.sh`.
- Gates: `tools/bridgerecon/run.sh` (stall, black hole, retry), `tools/bridgelong/run.sh`, `tools/bridgeheal/run.sh`, `tools/bridgesoak/run.sh`.
