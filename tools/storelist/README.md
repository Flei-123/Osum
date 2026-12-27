# tools/storelist

Gate `storelist`: the store window in the list view. `run.sh` starts `tools/store/run.sh` (window part; the list cases leave `store.view` unset to check the shipped default, the tile case sets `STORE_VIEW=tiles`) at scale 1, 1.5 (EDID 293x165 mm) and 2, plus a narrow window that scrolls (no pager);
`check.py` measures the rect dump against the constants of `kernel/user/storegeom.fi`. A tile-view window is the counter-probe.
The toggle write path (`settings.set store.view`) is not exercised here.
`click.sh` + `clickpoint.py` (list cases): a tap on the empty area under the last row opens nothing (counter-probe), a tap on a blank spot of the first row opens its detail page. Scroll by wheel/touch is not exercised here.
`rowsettled.py`: the first row is complete on the picture taken before any input (an entrance animation that waits for the mouse leaves half a card).
