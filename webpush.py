"""Web Push for Bill Watch: send a notification to a browser or phone that turned on alerts.

Implements the two standards browsers use, with the `cryptography` package only:
  * RFC 8291 message encryption (aes128gcm), so only the person's device can read the alert
  * RFC 8292 VAPID, which proves to the push service that the alert comes from Bill Watch

Keys: run `python billwatch.py vapid-keys` once on your own computer. The public key goes in
config.yaml (alerts.vapid_public_key); the private key goes in GitHub → Settings → Secrets as
VAPID_PRIVATE_KEY. Never commit the private key.
"""
import base64
import json
import os
import struct
import time
from urllib.parse import urlsplit

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.asymmetric.utils import decode_dss_signature
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.hmac import HMAC

RECORD_SIZE = 4096


def b64u(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def unb64u(text: str) -> bytes:
    text = (text or "").strip()
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def _hkdf_extract(salt: bytes, ikm: bytes) -> bytes:
    h = HMAC(salt, hashes.SHA256()); h.update(ikm); return h.finalize()


def _hkdf_expand(prk: bytes, info: bytes, length: int) -> bytes:
    h = HMAC(prk, hashes.SHA256()); h.update(info + b"\x01"); return h.finalize()[:length]


def _raw_public(key) -> bytes:
    return key.public_key().public_bytes(serialization.Encoding.X962,
                                         serialization.PublicFormat.UncompressedPoint)


def new_vapid_keys():
    """Return (public_key, private_key) as the base64url strings browsers and config expect."""
    priv = ec.generate_private_key(ec.SECP256R1())
    raw_priv = priv.private_numbers().private_value.to_bytes(32, "big")
    return b64u(_raw_public(priv)), b64u(raw_priv)


def _load_private(private_b64: str):
    return ec.derive_private_key(int.from_bytes(unb64u(private_b64), "big"), ec.SECP256R1())


def encrypt(payload: bytes, p256dh: str, auth: str, salt: bytes = None, server_key=None) -> bytes:
    """Encrypt one message for one subscription (RFC 8291, one aes128gcm record)."""
    ua_public = unb64u(p256dh)
    auth_secret = unb64u(auth)
    if len(ua_public) != 65 or len(auth_secret) != 16:
        raise ValueError("subscription keys have the wrong length")
    server_key = server_key or ec.generate_private_key(ec.SECP256R1())
    as_public = _raw_public(server_key)
    ua_key = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), ua_public)
    shared = server_key.exchange(ec.ECDH(), ua_key)
    ikm = _hkdf_expand(_hkdf_extract(auth_secret, shared), b"WebPush: info\x00" + ua_public + as_public, 32)
    salt = salt or os.urandom(16)
    prk = _hkdf_extract(salt, ikm)
    cek = _hkdf_expand(prk, b"Content-Encoding: aes128gcm\x00", 16)
    nonce = _hkdf_expand(prk, b"Content-Encoding: nonce\x00", 12)
    if len(payload) + 17 > RECORD_SIZE:
        raise ValueError("notification is too long")
    body = AESGCM(cek).encrypt(nonce, payload + b"\x02", None)
    return salt + struct.pack("!IB", RECORD_SIZE, len(as_public)) + as_public + body


def vapid_header(endpoint: str, private_b64: str, public_b64: str, contact: str) -> str:
    """The Authorization header that proves the alert comes from this Bill Watch (RFC 8292)."""
    parts = urlsplit(endpoint)
    claims = {"aud": f"{parts.scheme}://{parts.netloc}", "exp": int(time.time()) + 12 * 3600, "sub": contact}
    signing_input = (b64u(json.dumps({"typ": "JWT", "alg": "ES256"}, separators=(",", ":")).encode()) + "." +
                     b64u(json.dumps(claims, separators=(",", ":")).encode()))
    der = _load_private(private_b64).sign(signing_input.encode(), ec.ECDSA(hashes.SHA256()))
    r, s = decode_dss_signature(der)
    token = signing_input + "." + b64u(r.to_bytes(32, "big") + s.to_bytes(32, "big"))
    return f"vapid t={token}, k={public_b64}"


def send(session, sub: dict, message: dict, private_b64: str, public_b64: str, contact: str, ttl=86400):
    """Send one notification. Returns the HTTP status; 404 or 410 means the subscription is gone."""
    endpoint = sub["endpoint"]
    if not endpoint.startswith("https://"):
        return 400
    body = encrypt(json.dumps(message, separators=(",", ":")).encode(), sub["p256dh"], sub["auth"])
    r = session.post(endpoint, data=body, timeout=30, headers={
        "Content-Encoding": "aes128gcm", "Content-Type": "application/octet-stream",
        "TTL": str(ttl), "Urgency": "normal",
        "Authorization": vapid_header(endpoint, private_b64, public_b64, contact)})
    return r.status_code


if __name__ == "__main__":
    # Make a key pair without the rest of Bill Watch:  python webpush.py
    pub, priv = new_vapid_keys()
    print("Public key (put in config.yaml under alerts: vapid_public_key):\n  " + pub)
    print("Private key (GitHub → Settings → Secrets → Actions → New secret named VAPID_PRIVATE_KEY).\n"
          "Keep it secret; don't paste it anywhere else:\n  " + priv)
