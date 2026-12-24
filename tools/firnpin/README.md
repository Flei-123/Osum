# tools/firnpin

Gate `firnpin` (`check.sh`, host only): the Firn toolchain pin of `firn.toolchain` is installed, `lib/` shadows of the
toolchain are listed (`shadows.txt`) and differ, no vendored compiler, and what a kernel build does not cover still builds
under the pin: both boot loaders and every loadable module. Run it on every pin bump.
