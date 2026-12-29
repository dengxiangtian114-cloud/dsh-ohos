#!/usr/bin/env python3
"""Generate update-manifest.json for dsh-ohos in-app delta updates.

The updater (entry/src/main/ets/agent/UpdateManager.ets) reads the manifest
asset from the GitHub release. Each target chunk either points at a matching
byte range in the currently installed (old) HAP via `from`, or is downloaded
from the release HAP with an HTTP Range request.

Chunks are matched at fine granularity: a coarse 1 MiB block is recursively
split when it is not found verbatim in the base HAP, so small differences
(such as zip local-header timestamps or version strings) do not force a full
1 MiB block to be downloaded. Small reused gaps between downloaded pieces are
merged into the downloaded range to keep the number of HTTP requests low.

Usage:
  python3 tools/make-update-manifest.py \
      --version 0.2.6 \
      --target /path/dsh-ohos-v0.2.6-signed-debug.hap \
      --base /path/dsh-ohos-v0.2.5-signed-debug.hap --base-version 0.2.5 \
      --out update-manifest.json [--chunk-size 1048576]
"""
import argparse
import hashlib
import json
import os
import sys


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True)
    ap.add_argument("--target", required=True)
    ap.add_argument("--base", default="")
    ap.add_argument("--base-version", default="")
    ap.add_argument("--out", default="update-manifest.json")
    ap.add_argument("--chunk-size", type=int, default=1024 * 1024,
                    help="coarse maximum chunk size before splitting")
    ap.add_argument("--min-chunk", type=int, default=16 * 1024,
                    help="leaf size for unmatched regions; reused matches may be smaller")
    ap.add_argument("--merge-gap", type=int, default=64 * 1024,
                    help="merge downloaded ranges when the reused gap between them is <= this")
    ap.add_argument("--max-range", type=int, default=4 * 1024 * 1024,
                    help="maximum merged download range length (keeps each HTTP Range request bounded and retryable)")
    ap.add_argument("--search-window", type=int, default=32 * 1024 * 1024)
    args = ap.parse_args()

    with open(args.target, "rb") as f:
        target = f.read()
    base = b""
    if args.base and os.path.exists(args.base):
        with open(args.base, "rb") as f:
            base = f.read()
    base_len = len(base)
    chunk_size = max(1, args.chunk_size)
    min_chunk = max(1, min(args.min_chunk, chunk_size))
    merge_gap = max(0, args.merge_gap)
    max_range = max(1, args.max_range)

    raw = []  # [offset, length, from_or_None]
    last_from = -1
    last_o = -1
    find_calls = 0

    def match(data: bytes, o: int) -> int:
        nonlocal find_calls
        length = len(data)
        if base_len >= length:
            # Fast path: unchanged at the same offset, or at the offset
            # predicted by the previous match (entries after an insertion shift).
            if o + length <= base_len and base[o:o + length] == data:
                return o
            predicted = -1
            if last_from >= 0 and last_o >= 0:
                predicted = o + (last_from - last_o)
            if 0 <= predicted and predicted + length <= base_len and \
                    base[predicted:predicted + length] == data:
                return predicted
            if length >= min_chunk:
                find_calls += 1
                lo = max(0, o - args.search_window)
                hi = min(base_len, o + args.search_window + length)
                found = base.find(data, lo, hi)
                if found >= 0:
                    return found
        return -1

    def process(o: int, length: int) -> None:
        nonlocal last_from, last_o
        if length <= 0:
            return
        data = target[o:o + length]
        pos = match(data, o)
        if pos >= 0:
            raw.append([o, length, pos])
            last_from = pos
            last_o = o
            return
        if length <= min_chunk:
            raw.append([o, length, None])
            return
        half = length // 2
        process(o, half)
        process(o + half, length - half)

    o = 0
    while o < len(target):
        n = min(chunk_size, len(target) - o)
        process(o, n)
        o += n

    # Merge downloaded pieces across small reused gaps to cut HTTP request count.
    chunks = []
    i = 0
    while i < len(raw):
        item = raw[i]
        if item[2] is not None:
            chunks.append({"o": item[0], "l": item[1], "h": sha256_bytes(target[item[0]:item[0] + item[1]]),
                           "from": item[2]})
            i += 1
            continue
        start = item[0]
        end = item[0] + item[1]
        i += 1
        while i < len(raw):
            if raw[i][0] + raw[i][1] - start > max_range:
                break
            if raw[i][2] is None:
                end = raw[i][0] + raw[i][1]
                i += 1
                continue
            # Reused pieces up to the next downloaded piece.
            j = i
            while j < len(raw) and raw[j][2] is not None:
                j += 1
            if j < len(raw) and raw[j][2] is None and raw[j][0] - end <= merge_gap and \
                    raw[j][0] + raw[j][1] - start <= max_range:
                end = raw[j][0] + raw[j][1]
                i = j + 1
                continue
            break
        # Defensive split in case a single raw downloaded piece is larger than
        # max_range (for example when --min-chunk is configured above it).
        pos = start
        while pos < end:
            piece_end = min(end, pos + max_range)
            chunks.append({"o": pos, "l": piece_end - pos, "h": sha256_bytes(target[pos:piece_end])})
            pos = piece_end

    reused = sum(c["l"] for c in chunks if "from" in c)
    network = sum(c["l"] for c in chunks if "from" not in c)
    manifest = {
        "schema": 1,
        "version": args.version.lstrip("v"),
        "target": {
            "name": os.path.basename(args.target),
            "size": len(target),
            "sha256": hashlib.sha256(target).hexdigest(),
        },
        "chunks": chunks,
    }
    if base_len > 0:
        manifest["base"] = {
            "version": args.base_version.lstrip("v"),
            "name": os.path.basename(args.base),
            "size": base_len,
            "sha256": hashlib.sha256(base).hexdigest(),
        }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(manifest, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print("manifest version=%s target=%s size=%d chunks=%d reused=%d network=%d requests=%d find_calls=%d"
          % (args.version, os.path.basename(args.target), len(target),
             len(chunks), reused, network, sum(1 for c in chunks if "from" not in c), find_calls))
    if args.base and base_len == 0:
        print("warning: base file missing, all chunks download: %s" % args.base, file=sys.stderr)
    print("target sha256=%s" % manifest["target"]["sha256"])
    if base_len > 0:
        print("base   sha256=%s" % manifest["base"]["sha256"])
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
