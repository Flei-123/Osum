# module/store

Sources of the loadable drivers that the driver store loads: test and demo drivers of the gates (`*demo.fi`, `hw*.fi`, `ctx*.fi`,
`disp*.fi`, `trial*.fi`; shared code in `testlib/`), `intelthc.fi` with `thcmod/`, and the AMD probe and power packages (`amd*`, `amdlib/`,
`amdpwr/`, built by `tools/amdprobe/build.sh`). Single modules are built with `tools/module/build.sh`; `tools/firnpin`
builds them all so that a compiler pin bump cannot break them unnoticed.
