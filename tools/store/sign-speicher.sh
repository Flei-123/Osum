#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/store/sign-speicher.sh [--check]
#   Writes <pkg>.opk.sig next to every speicher/<xx>/<sha>.opk that lacks one, signed with the
#   system key bundle (the key devices trust in /system/schluessel.pub). stored and `opk install`
#   refuse a package without this file. --check only lists unsigned/invalid packages.
#   Env: STORE_DIR (/srv/store)  OSUM_BUND / OSUM_SIGN_PASS_FILE (as in tools/ota/publish.sh)
set -euo pipefail
cd "$(dirname "$0")/../.."
STORE=${STORE_DIR:-/srv/store}
BUND=${OSUM_BUND:-/root/.secrets/osum-ota-bund.json}
PASS_FILE=${OSUM_SIGN_PASS_FILE:-/root/.secrets/osum-ota-pass.txt}
PUB=$STORE/osum/aktuell/schluessel.pub
CHECK=${1:-}
[ -s "$PUB" ] || { echo "sign-speicher: $PUB missing" >&2; exit 1; }
if [ "$CHECK" != --check ]; then
    [ -s "$BUND" ] || { echo "sign-speicher: bundle $BUND missing" >&2; exit 1; }
    OSUM_SIGN_PASS=${OSUM_SIGN_PASS:-$(cat "$PASS_FILE")}
    export OSUM_SIGN_PASS
fi
export STORE BUND PUB CHECK
exec python3 -I - <<'PYEOF'
import importlib.util, os, subprocess, sys
sys.path.insert(0, "tools/lib")
import opkpfad
spec = importlib.util.spec_from_file_location("opkpy", opkpfad.path_2())
opk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(opk)
store, bund, check = os.environ["STORE"], os.environ["BUND"], os.environ["CHECK"] == "--check"
pub = open(os.environ["PUB"], "rb").read()
made = bad = good = 0
for root, _, files in sorted(os.walk(os.path.join(store, "speicher"))):
    for name in sorted(files):
        if not name.endswith(".opk"):
            continue
        path = os.path.join(root, name)
        data = open(path, "rb").read()
        sig_path = path + ".sig"
        if not os.path.isfile(sig_path) and not check:
            tmp = sig_path + ".new"
            subprocess.run([sys.executable, "tools/ota/keyring.py", bund, "signieren", path,
                            "-o", tmp, "--wer", "haupt"], check=True, capture_output=True)
            os.replace(tmp, sig_path)
            made += 1
        sig = open(sig_path, "rb").read() if os.path.isfile(sig_path) else b""
        if len(sig) == 64 and opk.ed25519_verify(pub, data, sig):
            good += 1
        else:
            bad += 1
            print("unsigned/invalid:", path)
print("sign-speicher: signed %d, valid %d, bad %d" % (made, good, bad))
sys.exit(1 if bad else 0)
PYEOF
