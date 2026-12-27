# tools/progcache

Gate `progcache` (quick, host only): the `$FIRNC` that `tools/lib/firnenv.sh` hands out gives the same object and the same
messages as the compiler, only without compiling the same sources twice.  Code under test: `tools/kernel/firnc-cached.sh`
and the program part of `tools/kernel/buildcache.sh`.
