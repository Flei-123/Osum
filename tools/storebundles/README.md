# tools/storebundles

Gate for the store release rule of preinstalled apps (`tools/store/check-bundles.sh`, `publish-bundles.sh --dry`) against a throw-away feed; the live store is not touched. Run: `bash tools/storebundles/run.sh`. Callers: `tools/qa/gates.tsv` (`storebundles`). See `docs/APP-STORE-SPLIT.md`.
