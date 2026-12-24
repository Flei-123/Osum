#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# tools/eap/make_certs.sh <dir> -- throw-away PKI for the EAP relay gate: a CA, a RADIUS
# server certificate (CN/SAN radius.htl.test) signed by it, and an unrelated CA
# (other.pem) for the "unknown issuer" case.
set -euo pipefail
d=$1
cd "$d"
q() { "$@" >/dev/null 2>&1; }
q openssl req -x509 -newkey rsa:2048 -nodes -keyout ca.key -out ca.pem -days 30 \
    -subj "/CN=HTL Gate CA" -addext basicConstraints=critical,CA:TRUE -addext keyUsage=keyCertSign
q openssl req -x509 -newkey rsa:2048 -nodes -keyout other.key -out other.pem -days 30 \
    -subj "/CN=Other CA" -addext basicConstraints=critical,CA:TRUE -addext keyUsage=keyCertSign
q openssl req -newkey rsa:2048 -nodes -keyout server.key -out server.csr -subj "/CN=radius.htl.test"
printf 'subjectAltName=DNS:radius.htl.test\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' > ext
q openssl x509 -req -in server.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out server.pem \
    -days 30 -extfile ext
# A long chain for the fragmentation case: intermediate CA and a server certificate with many names.
q openssl req -newkey rsa:4096 -nodes -keyout inter.key -out inter.csr -subj "/CN=HTL Gate Intermediate CA"
printf 'basicConstraints=critical,CA:TRUE\nkeyUsage=keyCertSign\n' > inter.ext
q openssl x509 -req -in inter.csr -CA ca.pem -CAkey ca.key -CAcreateserial -out inter.pem -days 30 -extfile inter.ext
names="DNS:radius.htl.test"
for i in $(seq 1 150); do names="$names,DNS:radius-node-$i.campus.htl.test"; done
printf 'subjectAltName=%s\nextendedKeyUsage=serverAuth\nbasicConstraints=CA:FALSE\n' "$names" > big.ext
q openssl x509 -req -in server.csr -CA inter.pem -CAkey inter.key -CAcreateserial -out big.pem -days 30 -extfile big.ext
cat big.pem inter.pem > chain.pem
