# tools/xremote

X-Remote for OrientOS. One store package `xremote` holds the window (`kernel/user/fvviewer.fi` +
`xrcard.fi`, built by `build-ui.sh` as the bundle's `start`) and the host (`xremoted` + `freeviewer-host`). The real
Linux GUI is not shipped: it needs a Mesa/LLVM runtime of about 80 MB that packages cannot depend on yet
(`docs/xremote/linux-gui.md`). Here: guest builds, staging, store package and QEMU gates.
Entry points: `publish.sh` (release to the store), `stage.sh` (build the package tree/opk),
`store.sh`, `guest*.sh`, `fps.sh`, `relayloss.sh` (gates `xrstore`, `xremote*`, `xrfps`, `xrrelayloss`).

Who may read the remote password over the action bus: `kernel/user/secretgate.fi`, gate `xrsecrets` (`secrets.sh`).

## For Nexus: publish a new version

    bash tools/xremote/publish.sh <path-to-freeviewer-host> <package-version> ["note"]

Run it from the osum repo (an up-to-date worktree of main). It checks the binary (ELF x86_64,
musl loader or static, runs `--version` with the guest's musl loader + libgcc_s), requires a
package version above the feed's, builds the opk, adds it to the catalog, signs, updates the
device feed, verifies https (INDEX line, opk, `.sig`), and runs gate `storecat`. Any failure
exits non-zero. `PUBLISH_DRY=1` stops after the build and leaves the live store untouched.
The package version (0.2.x) is separate from the host version printed by `--version` (0.30.x).

Where the binary comes from: source `/root/fvsrc` (git, crate `freeviewer`), built with
`/root/jarvis/data/orientos-xremote/build-host-musl.sh` (needs `LIBGCC_S=<Alpine musl libgcc_s.so.1>`):
`cargo build --release --locked --no-default-features --features host-only,osum-native
--bin freeviewer-host --target x86_64-unknown-linux-musl`, output
`target/x86_64-unknown-linux-musl/release/freeviewer-host` (dynamic against musl, `-crt-static` off).
`libgcc_s.so.1` is taken from `XR_DIR` (default `/root/jarvis/data/orientos-xremote/system`).
Open: the host build is not run in a QEMU guest by publish.sh (only the musl-loader smoke test).
