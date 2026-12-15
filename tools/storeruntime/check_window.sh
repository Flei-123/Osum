# SPDX-License-Identifier: GPL-2.0-only
# Sourced inside tools/store/run.sh when STORE_RUNTIME_CHECK=1 (catalog=runtime).
# Checks runtime badges in the main view and the safety line on the WASM detail page.

sawt "WASM · Sandbox" && ok "runtime badge 'WASM · Sandbox' is painted" || bad "missing runtime badge 'WASM · Sandbox'"
sawt "Nativ" && ok "runtime badge 'Nativ' is painted" || bad "missing runtime badge 'Nativ'"
if [ "${STORE_RUNTIME_DETAIL:-0}" = 1 ]; then
    mark
    key ctrl-f; typetext hal; sleep 2
    key down ret; sleep 3
    shot s3-detail-wasm
    # uitrace logs the leading ~28 bytes of wrapped labels; full text + permissions are verified in the PNG shot.
    sawt "Sicherheit: Isoliert" && ok "WASM detail page shows sandbox safety line" || bad "WASM detail page missing sandbox safety line"
fi
