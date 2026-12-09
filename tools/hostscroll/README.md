# tools/hostscroll

Gate `hostscroll` (r1327): host test of the event chain a fuiapp host program sees (sub-pixel scroll, wheel notches, SCROLL_END, spring), static wiring checks through `fuiapp/host` and `fuiscene/fsrun`+`fsctl` (scroll chaining from inner tables/text fields to the pane, pane content height from the deepest child, device-pixel bar), and 11 source mutations that must turn the checks red. Run: `bash tools/hostscroll/run.sh`.
