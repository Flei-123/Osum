# lib/httpget

HTTP/1.x response reading, one implementation for every client.

- `httpframe`: head, length, chunked and close framing; no std (also `kernel/user/wget.fi`).
- `httpbody`: decoded body into an `rt.Buf` (`knetz`, `jmlink`, `jarvisd`).
- `httpsink`, `httpfile`: digests and download-to-file for `fetch`.

Gates: `tools/fetchcut`, `tools/bigfetch`.
