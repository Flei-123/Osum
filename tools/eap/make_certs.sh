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
