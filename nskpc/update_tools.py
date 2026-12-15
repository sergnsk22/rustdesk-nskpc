#!/usr/bin/env python3
"""Инструменты подписи обновлений NSKPC-Remote.

  python3 nskpc/update_tools.py genkey
      Создаёт пару ключей Ed25519. PUBLIC -> секрет репозитория NSKPC_UPDATE_PUBKEY,
      PRIVATE -> секрет NSKPC_UPDATE_SIGNING_KEY. Приватный ключ храните только в секретах и не публикуйте.

  python3 nskpc/update_tools.py sign --repo владелец/репозиторий --tag v1.5.6 --version 1.5.6 --dir SignOutput
      Читает NSKPC-Remote-<version>-x86_64.exe/.msi из каталога, создаёт rustdesk-update.json и
      rustdesk-update.json.sig (приватный ключ берётся из переменной NSKPC_UPDATE_SIGNING_KEY).

Формат и контекст подписи должны совпадать с src/update_metadata.rs. Нужен пакет: pip install cryptography
"""
import argparse, base64, datetime, hashlib, json, os, sys
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives import serialization

KEY_ID = "nskpc-ed25519-1"          # = nskpc::UPDATE_KEY_ID
CONTEXT = b"RustDesk update metadata v1\n"  # = UPDATE_METADATA_SIGNATURE_CONTEXT
ARTIFACTS = [("exe", "NSKPC-Remote-{v}-x86_64.exe"), ("msi", "NSKPC-Remote-{v}-x86_64.msi")]

def genkey():
    sk = Ed25519PrivateKey.generate()
    seed = sk.private_bytes(serialization.Encoding.Raw, serialization.PrivateFormat.Raw, serialization.NoEncryption())
    pub = sk.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw)
    print("PUBLIC  (NSKPC_UPDATE_PUBKEY):      ", base64.b64encode(pub).decode())
    print("PRIVATE (NSKPC_UPDATE_SIGNING_KEY): ", base64.b64encode(seed).decode())

def sign(a):
    seed = base64.b64decode(os.environ["NSKPC_UPDATE_SIGNING_KEY"].strip())
    sk = Ed25519PrivateKey.from_private_bytes(seed)
    prefix = f"https://github.com/{a.repo}/releases/download/{a.tag}/"
    artifacts = []
    for fmt, pattern in ARTIFACTS:
        name = pattern.format(v=a.version)
        path = os.path.join(a.dir, name)
        if not os.path.exists(path):
            sys.exit(f"нет файла {path}")
        data = open(path, "rb").read()
        artifacts.append({"platform": "windows", "arch": "x86_64", "format": fmt, "url": prefix + name,
                          "file_name": name, "size": len(data), "sha256": hashlib.sha256(data).hexdigest()})
    meta = {"schema_version": 1, "app": "rustdesk", "package_id": "rustdesk", "version": a.version,
            "release_id": a.tag, "published_at": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "signature_key_id": KEY_ID, "artifacts": artifacts}
    meta_bytes = json.dumps(meta, separators=(",", ":")).encode()
    sig = sk.sign(CONTEXT + meta_bytes)
    sig_doc = {"schema_version": 1, "algorithm": "ed25519", "key_id": KEY_ID, "signature": base64.b64encode(sig).decode()}
    open(os.path.join(a.dir, "rustdesk-update.json"), "wb").write(meta_bytes)
    open(os.path.join(a.dir, "rustdesk-update.json.sig"), "w").write(json.dumps(sig_doc))
    print("signed", a.tag, [x["file_name"] for x in artifacts])

p = argparse.ArgumentParser()
sub = p.add_subparsers(dest="cmd", required=True)
sub.add_parser("genkey")
s = sub.add_parser("sign")
for k in ("repo", "tag", "version", "dir"):
    s.add_argument("--" + k, required=True)
args = p.parse_args()
genkey() if args.cmd == "genkey" else sign(args)
