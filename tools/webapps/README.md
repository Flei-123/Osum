# tools/webapps

Web pages as apps of their own (`/bin/webapp`, `kernel/user/webapp.fi`): own window without address bar, own
Firefox profile under `~/.webapps/<name>`, own name and icon in the store.

- `apps.tsv`: the registry, one line per web app. A new web app is one line plus its icon in `tools/svg/apps.tsv`.
- `mkpkgs.py --out DIR [--key KEY]`: the store packages (`start`, `web.app`, `store.meta`, symbol; needs `firefox`).
  Publishing needs the owner's go.
- Gate: the web app checks of `tools/lxapp/run.sh`.
