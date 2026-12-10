#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Gate wlan-sae: lib/wlan/sae*.fi (WPA3-Personal, group 19) against
# IEEE 802.11-2020 Annex J.10 (hostapd sae_tests vectors, pinned below) and
# the independent Python model tools/wlan/sae_ref.py, plus mutants.
set -uo pipefail
cd "$(dirname "$0")/../.."
. tools/lib/firnenv.sh
D=$(mktemp -d); trap 'rm -rf "$D"' EXIT
pass=0; fail=0
ok()  { pass=$((pass+1)); printf '  OK    %s\n' "$1"; }
bad() { fail=$((fail+1)); printf '  FAIL  %s\n' "$1"; }
echo "== wlan-sae: SAE group 19 (hunting and pecking, hash to element) =="

# hostapd src/common/common_module_tests.c sae_tests(): local_commit (after
# the group), kck, pmk, pmkid, pwe_19_x/y. Pinned so the model is not the only
# witness.
cat > "$D/anchor" <<'X'
scalar 2e2c0f0db52440ad146d967114ce005ce1eab0aa2c2e5c2871b774f6c2575c65
element d5ad9e00829707aa36ba8b859738fc961d08243505f47c035376d7ac4bc8d7b95083bf43827d0fc31ed778dd3671fd21a46d1091d64b6f9a1e1272621325dbe1
kck 1e733f6d9bd53256287304338831b09a39406d121017073a5c30db36f36cb81a
pmk 4e4dfab1a2dd8ac1a91790f953faaa452ae5c6873ab75b63605ba663f8a7fe59
pmkid 8747a600eea3f9f22475df58ca1e5498
h2e_pwe c93049b9e64000f848201649e999f2b5c22dea69b5632c9df4d633b8aa1f6c1e73634e94b53d82e7383a8d258199d9dc1a5ee8269d060382ccbf33e614ff59a0
X

python3 -I tools/wlan/sae_ref.py > "$D/want" || { bad "reference model runs"; echo "RESULT pass=$pass fail=$fail"; exit 1; }
while read -r line; do
    grep -qxF "$line" "$D/want" && ok "model matches hostapd: ${line%% *}" || bad "model vs hostapd: ${line%% *}"
done < "$D/anchor"

if $FIRNC tools/wlan/sae.fi -o "$D/t" 2> "$D/err"; then ok "tools/wlan/sae.fi builds"; else bad "build"; head -20 "$D/err"; echo "RESULT pass=$pass fail=$fail"; exit 1; fi
"$D/t" > "$D/out" 2>&1
n=0
while read -r want; do
    n=$((n+1)); got=$(sed -n "${n}p" "$D/out")
    [ "$got" = "$want" ] && ok "line $n: ${want%% *}" || bad "line $n: got '${got:0:60}' want '${want:0:60}'"
done < "$D/want"
[ "$(wc -l < "$D/out")" -eq "$(wc -l < "$D/want")" ] && ok "no extra output" || bad "line count differs"

mut() {
    rm -rf "$D/m"; mkdir -p "$D/m" && cp -r lib/. "$D/m/"; sed -i "$2" "$D/m/wlan/$1"
    if cmp -s "lib/wlan/$1" "$D/m/wlan/$1"; then bad "mutant did not apply: $3"; return; fi
    if FIRNLIB="$D/m" $FIRNC tools/wlan/sae.fi -o "$D/mm" 2> /dev/null \
        && timeout 20 "$D/mm" > "$D/mo" 2> /dev/null && cmp -s "$D/mo" "$D/want"; then
        bad "mutant NOT caught: $3"
    else
        ok "mutant caught: $3"
    fi
}
mut sae_pwe.fi 's/(sae_field.field_lsb(f, \&y) ^ odd)/(sae_field.field_lsb(f, \&y) ^ odd ^ 1)/' "y parity of the PWE"
mut sae_pwe.fi 's/fffffffffffffffffffffff5"/fffffffffffffffffffffff4"/' "SSWU constant z"
mut sae_pwe.fi 's/"SAE Hash to Element u2 P2"/"SAE Hash to Element u1 P1"/' "H2E second label"
mut sae_pwe.fi 's/& ~found/\& found/' "first hunting round wins"
mut sae_field.fi 's/big.mont_mul(&(\*f).mp, &hr, &hi, &(\*f).mp.rr)/big.mont_mul(\&(*f).mp, \&hr, \&hi, \&(*f).mp.one)/' "reduce48 high half"
mut sae.fi '/    sae_field.field_neg(&f, &y, &y)/d' "commit element negated"
mut sae.fi 's/(\&(\*s).peer_scalar\[0\]) as u64,$/(\&(*s).scalar[0]) as u64,/' "confirm field order"
mut sae.fi 's/    if reflected { return false }//' "reflection check"
mut sae_frame.fi 's/{ STATUS_HASH_TO_ELEMENT } else/{ STATUS_SUCCESS } else/' "H2E status code 126"
mut sae_frame.fi 's/if !h2e \&\& n != COMMIT_FIELDS { return false }//' "trailing bytes in H&P commit"
echo "RESULT pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
