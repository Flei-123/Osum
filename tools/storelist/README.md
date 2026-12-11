# tools/storelist

Gate `storelist`: the store window in the list view. `run.sh` starts `tools/store/run.sh` (window part, `STORE_LIST=1`
puts `store.view=list` into `/etc/settings.db`) at scale 1, 1.5 (EDID 293x165 mm) and 2, plus a narrow window with a pager;
`check.py` measures the rect dump against the constants of `kernel/user/storegeom.fi`. A tile-view window is the counter-probe.
The toggle write path (`settings.set store.view`) is not exercised here.
