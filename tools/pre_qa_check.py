#!/usr/bin/env python3
"""r16 pre-QA. Stdlib only. GO means ready for 遊測, not a Note10+ pass.

P0 checks read the shipped APK. Project fonts alone are not enough.
"""
from __future__ import annotations

import argparse
import hashlib
import struct
import subprocess
import zipfile
from pathlib import Path

CONFIG = {
    "expected_cert_sha256": "a5e16b2ab309a3478e0cd28304daae179bd0e85c7a7940592101b2aa77127b10",
    "blocked_cert_sha256": "5d1306ce9f842382f2430447964a90586bb582a8ccf9f88e4e5fe603ed27de6f",
    "font_files": [
        "art/fonts/GenWanMin2TC-R.subset.otf",
        "art/fonts/GenWanMin2TC-SB.subset.otf",
        "art/fonts/vc27_label_fallback.otf",
    ],
    "must_have_chars": "煮嘿勤力懶散黐人",
    "apk_font_required": "勤力懶散黐人",
    "entry_needles": [b"Vc27PreviewApp", b"getCommandLine", b"--vc27-preview"],
    "forbidden_needles": [
        b"Lcom/android/vending/billing/BillingClient",
        b"com.android.vending.billing",
    ],
}


def norm_sha(text: str) -> str:
    return text.replace(":", "").replace(" ", "").lower()


def cmap_chars(path: Path) -> set[str]:
    data = path.read_bytes()
    if len(data) < 12:
        return set()
    num = struct.unpack_from(">H", data, 4)[0]
    cmap_off = None
    for i in range(num):
        tag, _chk, off, _ln = struct.unpack_from(">4sIII", data, 12 + i * 16)
        if tag == b"cmap":
            cmap_off = off
            break
    if cmap_off is None:
        return set()
    _ver, ntab = struct.unpack_from(">HH", data, cmap_off)
    found: set[str] = set()
    for i in range(ntab):
        plat, enc, off = struct.unpack_from(">HHI", data, cmap_off + 4 + i * 8)
        start = cmap_off + off
        fmt = struct.unpack_from(">H", data, start)[0]
        if fmt == 4 and (plat, enc) in {(3, 1), (0, 3)}:
            found |= _cmap4(data, start)
        elif fmt == 12 and (plat, enc) in {(3, 10), (0, 4)}:
            found |= _cmap12(data, start)
    return found


def _cmap4(data: bytes, start: int) -> set[str]:
    seg = struct.unpack_from(">H", data, start + 6)[0] // 2
    end = start + 14
    ends = struct.unpack_from(">%dH" % seg, data, end)
    starts = struct.unpack_from(">%dH" % seg, data, end + 2 + seg * 2)
    deltas = struct.unpack_from(">%dh" % seg, data, end + 2 + seg * 4)
    range_off = end + 2 + seg * 6
    ranges = struct.unpack_from(">%dH" % seg, data, range_off)
    out: set[str] = set()
    for i in range(seg):
        if ends[i] == 0xFFFF and starts[i] == 0xFFFF:
            continue
        for cp in range(starts[i], ends[i] + 1):
            if ranges[i] == 0:
                glyph = (cp + deltas[i]) & 0xFFFF
            else:
                glyph_pos = range_off + i * 2 + ranges[i] + (cp - starts[i]) * 2
                if glyph_pos + 2 > len(data):
                    continue
                glyph = struct.unpack_from(">H", data, glyph_pos)[0]
                if glyph:
                    glyph = (glyph + deltas[i]) & 0xFFFF
            if glyph:
                out.add(chr(cp))
    return out


def _cmap12(data: bytes, start: int) -> set[str]:
    n = struct.unpack_from(">I", data, start + 12)[0]
    out: set[str] = set()
    pos = start + 16
    for _i in range(n):
        a, b, _g = struct.unpack_from(">III", data, pos)
        pos += 12
        for cp in range(a, b + 1):
            out.add(chr(cp))
    return out


def apk_bytes(apk: Path, suffix: str) -> list[tuple[str, bytes]]:
    out: list[tuple[str, bytes]] = []
    if not apk.is_file():
        return out
    with zipfile.ZipFile(apk) as zf:
        for name in zf.namelist():
            if name.endswith(suffix):
                out.append((name, zf.read(name)))
    return out


def cert_sha(apk: Path) -> str:
    got = _cert_from_apk_sig_block(apk)
    if got:
        return got
    for tool in ("apksigner",):
        proc = subprocess.run(
            [tool, "verify", "--print-certs", str(apk)],
            capture_output=True, text=True,
        )
        for line in (proc.stdout + proc.stderr).splitlines():
            if "SHA-256" in line or "SHA256" in line:
                return norm_sha(line.split(":", 1)[-1])
    return ""


def _cert_from_apk_sig_block(apk: Path) -> str:
    data = apk.read_bytes()
    # End of central directory.
    eocd = data.rfind(b"PK\x05\x06")
    if eocd < 0:
        return ""
    cd_off = struct.unpack_from("<I", data, eocd + 16)[0]
    magic = b"APK Sig Block 42"
    if data[cd_off - 16:cd_off] != magic:
        return ""
    size2 = struct.unpack_from("<Q", data, cd_off - 24)[0]
    start = cd_off - 8 - size2
    if struct.unpack_from("<Q", data, start)[0] != size2:
        return ""
    pos = start + 8
    end = cd_off - 24
    while pos + 12 <= end:
        ln, ident = struct.unpack_from("<QI", data, pos)
        pair = data[pos + 12:pos + 8 + ln]
        pos += 8 + ln
        if ident == 0x7109871A and pair:
            digest = _sha_from_v2_signers(pair)
            if digest:
                return digest
    return ""


def _sha_from_v2_signers(block: bytes) -> str:
    if len(block) < 4:
        return ""
    seq_len = struct.unpack_from("<I", block, 0)[0]
    signers = block[4:4 + seq_len]
    if len(signers) < 4:
        return ""
    signer_len = struct.unpack_from("<I", signers, 0)[0]
    signer = signers[4:4 + signer_len]
    if len(signer) < 4:
        return ""
    signed_len = struct.unpack_from("<I", signer, 0)[0]
    signed = signer[4:4 + signed_len]
    if len(signed) < 4:
        return ""
    dig_len = struct.unpack_from("<I", signed, 0)[0]
    certs = signed[4 + dig_len:]
    if len(certs) < 4:
        return ""
    certs_len = struct.unpack_from("<I", certs, 0)[0]
    body = certs[4:4 + certs_len]
    if len(body) < 4:
        return ""
    cert_len = struct.unpack_from("<I", body, 0)[0]
    cert = body[4:4 + cert_len]
    if not cert:
        return ""
    return hashlib.sha256(cert).hexdigest()


def wanted_chars(root: Path) -> str:
    text = CONFIG["must_have_chars"]
    for rel in ("docs/r16-接口契約.md", "CODEBASE_TRUTH.md"):
        path = root / rel
        if path.is_file():
            for ch in path.read_text(encoding="utf-8"):
                if ord(ch) > 127 and ch not in text:
                    text += ch
    return text


def _rscc_decompress(raw: bytes):
    if not raw.startswith(b"RSCC") or len(raw) < 16:
        return None
    _mode, block, total = struct.unpack_from("<III", raw, 4)
    if block == 0:
        return None
    count = total // block + 1
    pos = 16
    sizes = []
    for _i in range(count):
        if pos + 4 > len(raw):
            return None
        sizes.append(struct.unpack_from("<I", raw, pos)[0])
        pos += 4
    try:
        import zstandard
    except ImportError:
        return None
    dec = zstandard.ZstdDecompressor()
    out = bytearray()
    for size in sizes:
        out += dec.decompress(raw[pos:pos + size])
        pos += size
    return bytes(out)


def _embedded_font_cmaps(blob: bytes) -> set[str]:
    found: set[str] = set()
    pos = 0
    while True:
        hit = blob.find(b"\x00\x01\x00\x00", pos)
        if hit < 0 or hit + 12 > len(blob):
            break
        num = struct.unpack_from(">H", blob, hit + 4)[0]
        if not 8 < num < 40 or blob[hit + 12:hit + 16] != b"GDEF":
            pos = hit + 1
            continue
        end = 0
        ok = True
        for i in range(num):
            base = hit + 12 + i * 16
            if base + 16 > len(blob):
                ok = False
                break
            _tag, _chk, off, ln = struct.unpack_from(">4sIII", blob, base)
            end = max(end, off + ln)
        if ok and end <= len(blob) - hit:
            found |= cmap_chars_bytes(blob[hit:hit + end])
        pos = hit + 1
    return found


def cmap_chars_bytes(data: bytes) -> set[str]:
    # Same cmap walk as a file, on an already-sliced sfnt.
    if len(data) < 12:
        return set()
    num = struct.unpack_from(">H", data, 4)[0]
    cmap_off = None
    for i in range(min(num, 80)):
        base = 12 + i * 16
        if base + 16 > len(data):
            return set()
        tag, _chk, off, _ln = struct.unpack_from(">4sIII", data, base)
        if tag == b"cmap":
            cmap_off = off
            break
    if cmap_off is None or cmap_off >= len(data):
        return set()
    return _cmap_at(data, cmap_off)


def _cmap_at(data: bytes, cmap_off: int) -> set[str]:
    if cmap_off + 4 > len(data):
        return set()
    _ver, ntab = struct.unpack_from(">HH", data, cmap_off)
    found: set[str] = set()
    for i in range(ntab):
        rec = cmap_off + 4 + i * 8
        if rec + 8 > len(data):
            break
        plat, enc, off = struct.unpack_from(">HHI", data, rec)
        start = cmap_off + off
        if start + 2 > len(data):
            continue
        fmt = struct.unpack_from(">H", data, start)[0]
        if fmt == 4 and (plat, enc) in {(3, 1), (0, 3)}:
            found |= _cmap4(data, start)
        elif fmt == 12 and (plat, enc) in {(3, 10), (0, 4)}:
            found |= _cmap12(data, start)
    return found


def check_font(root: Path, apk: Path | None, chars: str) -> tuple[bool, str]:
    required = CONFIG["apk_font_required"]
    covered: set[str] = set()
    for rel in CONFIG["font_files"]:
        path = root / rel
        if not path.is_file():
            return False, "missing font %s" % rel
        covered |= cmap_chars(path)
    missing_proj = [ch for ch in required if ch not in covered]
    if missing_proj:
        return False, "project fonts miss %s" % "".join(missing_proj)
    if apk is None or not apk.is_file():
        return False, "no APK fontdata to inspect"
    blobs = apk_bytes(apk, ".fontdata")
    if not blobs:
        return False, "APK has no .fontdata"
    inside: set[str] = set()
    decoded = 0
    for _name, raw in blobs:
        plain = _rscc_decompress(raw)
        if plain is None:
            continue
        decoded += 1
        inside |= _embedded_font_cmaps(plain)
    if decoded == 0:
        return False, "could not decode APK .fontdata"
    need = required + "".join(ch for ch in chars if ch not in required)
    missing_apk = [ch for ch in need if ch not in inside]
    if missing_apk:
        flag = " 黐 missing from shipped APK font" if "黐" in missing_apk else ""
        return False, "APK fontdata cmap miss %s%s" % ("".join(missing_apk), flag)
    if "黐" not in inside:
        return False, "黐 missing from shipped APK font"
    return True, "project cmap and %d decoded APK fontdata cmaps" % decoded


def check_entry(apk: Path | None) -> tuple[bool, str]:
    if apk is None or not apk.is_file():
        return False, "no APK dex"
    dex = b"".join(raw for _n, raw in apk_bytes(apk, ".dex"))
    pack = b"".join(raw for _n, raw in apk_bytes(apk, ".sparsepck"))
    if not dex:
        return False, "APK has no dex"
    missing = [n.decode() for n in CONFIG["entry_needles"] if n not in dex]
    if missing:
        return False, "dex missing %s" % ",".join(missing)
    if not pack:
        return False, "APK has no sparsepck"
    return True, "dex entry and sparsepck present"


def check_forbidden(apk: Path | None) -> tuple[bool, str]:
    if apk is None or not apk.is_file():
        return False, "no APK to scan"
    blob = b"".join(raw for _n, raw in apk_bytes(apk, ".dex"))
    blob += b"".join(raw for _n, raw in apk_bytes(apk, ".sparsepck"))
    hit = [n.decode() for n in CONFIG["forbidden_needles"] if n in blob]
    if hit:
        return False, "shipped pack contains %s" % ",".join(hit)
    return True, "dex and sparsepck have no billing API"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--project", default=".")
    parser.add_argument("--apk", default="")
    parser.add_argument("--baseline-apk", default="")
    args = parser.parse_args()
    root = Path(args.project).resolve()
    apk = Path(args.apk) if args.apk else None
    chars = wanted_chars(root)
    expect = norm_sha(CONFIG["expected_cert_sha256"])
    got = cert_sha(apk) if apk and apk.is_file() else ""
    cert_ok = got == expect and got != norm_sha(CONFIG["blocked_cert_sha256"])
    font_ok, font_msg = check_font(root, apk, chars)
    entry_ok, entry_msg = check_entry(apk)
    forbid_ok, forbid_msg = check_forbidden(apk)
    rows = [
        ("P0_CERT", cert_ok, got or "missing"),
        ("P0_FONT", font_ok, font_msg),
        ("P0_ENTRY", entry_ok, entry_msg),
        ("P0_FORBIDDEN", forbid_ok, forbid_msg),
    ]
    print("pre_qa project=%s" % root)
    print("pre_qa apk=%s" % (apk if apk else "(none)"))
    if args.baseline_apk:
        print("pre_qa baseline=%s" % args.baseline_apk)
    print("must_have_chars=%d" % len(chars))
    for name, ok, detail in rows:
        print("%s %s %s" % (name, "PASS" if ok else "FAIL", detail))
    if all(ok for _n, ok, _d in rows):
        print("結論：GO")
        print("GO means ready for 遊測, not Note10+ PASS and not 60fps.")
        return 0
    print("結論：NO-GO")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
