# tools/storebundles

Gate for the store release rule of preinstalled apps (`tools/store/check-bundles.sh`, `publish-bundles.sh --dry`) against a throw-away feed; the live store is not touched. Run: `bash tools/storebundles/run.sh`. Callers: `tools/qa/gates.tsv` (`storebundles`). See `docs/APP-STORE-SPLIT.md`.

It also guards the device update path: the INFO `version=` inside the package must equal the package version (counter-proof: INFO left at the image version fails), because the kernel replaces an image bundle only for a strictly newer INFO version (`kernel/user/opk/opkimage.fi`; QEMU side: gate `explorerpkg`).

`splitfeed.sh` checks that `opk-feed-live.sh` replaces a split package together with its parts and refuses one with a missing part.
