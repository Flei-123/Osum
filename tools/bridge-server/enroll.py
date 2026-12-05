#!/usr/bin/env python3
import argparse
import hashlib
import hmac
import json
import os
import secrets
import sys
import time

STORE_NAME = 'enroll_tokens.json'
TOKEN_BYTES = 32
MAX_TOKEN_LEN = 128
MIN_PREFIX = 8


def store_path(root):
    return os.path.join(root, STORE_NAME)


def token_hash(token):
    return hashlib.sha256(token.encode('ascii', 'replace')).hexdigest()


def load(root):
    try:
        with open(store_path(root)) as f:
            data = json.load(f)
    except FileNotFoundError:
        return []
    tokens = data.get('tokens') if isinstance(data, dict) else None
    return tokens if isinstance(tokens, list) else []


def save(root, tokens):
    path = store_path(root)
    tmp = path + '.new'
    with open(tmp, 'w') as f:
        json.dump({'tokens': tokens}, f, indent=1)
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def owner_of(root, token):
    """Account uid the token is bound to, or None (unknown, revoked, malformed)."""
    if not token or len(token) > MAX_TOKEN_LEN:
        return None
    digest = token_hash(token)
    try:
        tokens = load(root)
    except (OSError, ValueError):
        return None
    for t in tokens:
        if hmac.compare_digest(str(t.get('sha256', '')), digest) and not t.get('revoked'):
            return str(t.get('uid') or '') or None
    return None


def create(root, uid, note=''):
    token = secrets.token_hex(TOKEN_BYTES)
    tokens = load(root)
    tokens.append({'sha256': token_hash(token), 'uid': uid, 'note': note,
                   'created': int(time.time()), 'revoked': False})
    save(root, tokens)
    return token


def revoke(root, prefix):
    if len(prefix) < MIN_PREFIX:
        raise ValueError('hash prefix needs at least %d hex digits' % MIN_PREFIX)
    tokens = load(root)
    hits = [t for t in tokens if str(t.get('sha256', '')).startswith(prefix)]
    if len(hits) != 1:
        raise ValueError('prefix matches %d tokens, need exactly 1' % len(hits))
    hits[0]['revoked'] = True
    save(root, tokens)


def main():
    ap = argparse.ArgumentParser(description='Manage bridge enrollment tokens.')
    ap.add_argument('--root', default='/srv/bruecke')
    sub = ap.add_subparsers(dest='cmd', required=True)
    c = sub.add_parser('create')
    c.add_argument('--uid', required=True)
    c.add_argument('--note', default='')
    sub.add_parser('list')
    r = sub.add_parser('revoke')
    r.add_argument('prefix')
    a = ap.parse_args()
    if a.cmd == 'create':
        print(create(a.root, a.uid, a.note))
    elif a.cmd == 'list':
        for t in load(a.root):
            state = 'revoked' if t.get('revoked') else 'active'
            print('%s  %-8s %s  %s' % (str(t.get('sha256', ''))[:16], state, t.get('uid', ''), t.get('note', '')))
    else:
        try:
            revoke(a.root, a.prefix)
        except ValueError as e:
            print('enroll: %s' % e, file=sys.stderr)
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
