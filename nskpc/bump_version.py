#!/usr/bin/env python3
"""Повышение версии перед релизом: python3 nskpc/bump_version.py 1.5.6
Меняет Cargo.toml, libs/portable/Cargo.toml, flutter/pubspec.yaml (увеличивает номер сборки +N) и Cargo.lock.
После этого: git commit, git tag v1.5.6, git push --tags — workflow соберёт и опубликует релиз."""
import os, re, sys
if len(sys.argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+", sys.argv[1]):
    sys.exit("использование: bump_version.py X.Y.Z")
new = sys.argv[1]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
def sub(path, pattern, repl, flags=0):
    p = os.path.join(root, path); s = open(p, encoding="utf-8").read()
    s2, n = re.subn(pattern, repl, s, count=1, flags=flags)
    if n != 1: sys.exit(f"{path}: не найдено поле версии")
    open(p, "w", encoding="utf-8").write(s2)
sub("Cargo.toml", r'(?m)^version = "[^"]+"', f'version = "{new}"')
sub("libs/portable/Cargo.toml", r'(?m)^version = "[^"]+"', f'version = "{new}"')
p = os.path.join(root, "flutter/pubspec.yaml"); s = open(p, encoding="utf-8").read()
m = re.search(r"(?m)^version: [\d.]+\+(\d+)", s)
open(p, "w", encoding="utf-8").write(s.replace(m.group(0), f"version: {new}+{int(m.group(1)) + 1}", 1))
for pkg in ("rustdesk", "rustdesk-portable-packer"):
    sub("Cargo.lock", rf'(name = "{pkg}"\nversion = )"[^"]+"', rf'\1"{new}"')
print("версия:", new)
