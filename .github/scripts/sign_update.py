"""Describe a release's downloads and sign the description for the app.

Usage: UPDATE_SIGNING_KEY=<hex> python3 sign_update.py VERSION TAG name=file ...

Prints the update notice that docs/version.json publishes. The app installs a
download only if this signature checks out against the key compiled into it,
and the file matches the size and SHA-256 named here. Only the standard
library touches the key: BIP340 Schnorr signatures over secp256k1, as in the
reference implementation at https://github.com/bitcoin/bips/blob/master/bip-0340.mediawiki
"""
import hashlib
import json
import os
import pathlib
import re
import sys

p = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEFFFFFC2F
n = 0xFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFEBAAEDCE6AF48A03BBFD25E8CD0364141
G = (
    0x79BE667EF9DCBBAC55A06295CE870B07029BFCDB2DCE28D959F2815B16F81798,
    0x483ADA7726A3C4655DA4FBFC0E1108A8FD17B448A68554199C47D08FFB10D4B8,
)
# The app checks the same words, so a signature can't be reused elsewhere.
CONTEXT = b'HopFerry update 1\n'
DOWNLOADS = 'https://github.com/hopferry/hopferry/releases/download/'


def tagged(tag, data):
    t = hashlib.sha256(tag.encode()).digest()
    return hashlib.sha256(t + t + data).digest()


def add(a, b):
    if a is None:
        return b
    if b is None:
        return a
    if a[0] == b[0] and a[1] != b[1]:
        return None
    if a == b:
        lam = 3 * a[0] * a[0] * pow(2 * a[1], p - 2, p) % p
    else:
        lam = (b[1] - a[1]) * pow(b[0] - a[0], p - 2, p) % p
    x = (lam * lam - a[0] - b[0]) % p
    return x, (lam * (a[0] - x) - a[1]) % p


def mul(point, k):
    result = None
    for i in range(256):
        if (k >> i) & 1:
            result = add(result, point)
        point = add(point, point)
    return result


def num(b):
    return int.from_bytes(b, 'big')


def raw(x):
    return x.to_bytes(32, 'big')


def public(secret):
    d = num(secret)
    if not 0 < d < n:
        raise ValueError('Signing key out of range')
    return raw(mul(G, d)[0])


def lift(x):
    if x >= p:
        return None
    c = (pow(x, 3, p) + 7) % p
    y = pow(c, (p + 1) // 4, p)
    if c != y * y % p:
        return None
    return x, y if y % 2 == 0 else p - y


def verify(msg, key, sig):
    P = lift(num(key))
    r, s = num(sig[:32]), num(sig[32:])
    if P is None or r >= p or s >= n:
        return False
    e = num(tagged('BIP0340/challenge', sig[:32] + key + msg)) % n
    R = add(mul(G, s), mul(P, n - e))
    return R is not None and R[1] % 2 == 0 and R[0] == r


def sign(msg, secret, aux):
    d = num(secret)
    P = mul(G, d)
    if not 0 < d < n:
        raise ValueError('Signing key out of range')
    if P[1] % 2:
        d = n - d
    t = raw(d ^ num(tagged('BIP0340/aux', aux)))
    k = num(tagged('BIP0340/nonce', t + raw(P[0]) + msg)) % n
    if k == 0:
        raise ValueError('Try again')
    R = mul(G, k)
    if R[1] % 2:
        k = n - k
    e = num(tagged('BIP0340/challenge', raw(R[0]) + raw(P[0]) + msg)) % n
    sig = raw(R[0]) + raw((k + e * d) % n)
    if not verify(msg, raw(P[0]), sig):
        raise ValueError('Signature did not verify')
    return sig


def notice(version, tag, files, secret):
    if not re.fullmatch(r'\d{1,6}\.\d{1,6}\.\d{1,6}', version):
        raise ValueError('Expected a plain version such as 1.2.3')
    if not re.fullmatch(r'v[0-9][0-9a-zA-Z.-]+', tag):
        raise ValueError('Unexpected tag')
    described = {}
    for name, path in files:
        data = pathlib.Path(path).read_bytes()
        described[name] = {
            'url': DOWNLOADS + tag + '/' + pathlib.Path(path).name,
            'sha256': hashlib.sha256(data).hexdigest(),
            'size': len(data),
        }
    signed = json.dumps({'version': version, 'files': described},
                        separators=(',', ':'), sort_keys=True)
    digest = hashlib.sha256(CONTEXT + signed.encode()).digest()
    # BIP340 permits fixed extra randomness. The same files then give the same
    # signature, so the release workflow can run again.
    sig = sign(digest, secret, bytes(32))
    return {'version': version, 'signed': signed, 'sig': sig.hex()}


if __name__ == '__main__':
    secret = bytes.fromhex(os.environ.pop('UPDATE_SIGNING_KEY').strip())
    version, tag, *pairs = sys.argv[1:]
    files = [pair.split('=', 1) for pair in pairs]
    print(json.dumps(notice(version, tag, files, secret), separators=(',', ':')))
