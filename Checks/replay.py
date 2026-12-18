#!/usr/bin/env python3
"""Local diagnostic replay of one legacy RoomPlan observation. No media or address export."""
import argparse
import base64
import binascii
from collections import Counter
import json
import math
import mmap
import os
from pathlib import Path
import re
import sys

MAX_JSON = 24 * 1024 * 1024
GROUPS = ("wall", "door", "opening", "window")


class Invalid(ValueError):
    pass


def unique_pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise Invalid("Duplicate field in the scan.")
        result[key] = value
    return result


def parse_json(data):
    try:
        return json.loads(data, object_pairs_hook=unique_pairs)
    except (UnicodeError, json.JSONDecodeError, RecursionError) as exc:
        raise Invalid("Invalid JSON or encoding.") from exc


def unpack(package):
    # Version 1 stores the files last, with base64 strings for their values.
    # Walk over those strings without allocating or decoding the video.
    header = re.search(rb'"files"\s*:\s*\{', package[:8192])
    if not header:
        raise Invalid("Missing the version 1 files section.")
    metadata = parse_json(package[:header.start()] + b'"files":{}}')
    if not isinstance(metadata, dict) or metadata.get("format") != "beleef-scan" or type(metadata.get("version")) is not int or metadata["version"] != 1:
        raise Invalid("Expected a version 1 Beleef scan.")
    field = re.compile(rb'\s*"([^"\r\n]{1,1024})"\s*:\s*"')
    separator = re.compile(rb'\s*([,}])')
    pos, raw = header.end(), None
    while True:
        match = field.match(package, pos)
        if not match:
            raise Invalid("Unsupported files section.")
        start = match.end()
        end = package.find(b'"', start)
        if end == -1:
            raise Invalid("Truncated scan.")
        if parse_json(b'"' + match[1] + b'"') == "scan.json":
            if raw is not None or end - start > MAX_JSON * 2:
                raise Invalid("Duplicate or oversized scan.json.")
            try:
                raw = base64.b64decode(package[start:end].replace(b"\\/", b"/"), validate=True)
            except binascii.Error as exc:
                raise Invalid("Invalid scan.json encoding.") from exc
        delim = separator.match(package, end + 1)
        if not delim:
            raise Invalid("Invalid files section.")
        pos = delim.end()
        if delim[1] == b"}":
            break
    if len(package) - pos > 8192 or package[pos:].strip() != b"}":
        raise Invalid("Expected files as the last field.")
    if not raw or len(raw) > MAX_JSON:
        raise Invalid("Missing or oversized scan.json.")
    return raw


def load(path):
    size = path.stat().st_size
    if size <= 0 or size > 2 * 1024**3:
        raise Invalid("Empty or oversized file.")
    if path.suffix.lower() == ".beleefscan":
        with path.open("rb") as source, mmap.mmap(source.fileno(), 0, access=mmap.ACCESS_READ) as package:
            raw = unpack(package)
    elif path.suffix.lower() == ".json" and size <= MAX_JSON:
        raw = path.read_bytes()
    else:
        raise Invalid("Use a .beleefscan or an extracted scan.json up to 24 MiB.")
    scan = parse_json(raw)
    if not isinstance(scan, dict) or not isinstance(scan.get("pieces", []), list):
        raise Invalid("Missing scan structure.")
    return scan


def vector(value, count):
    if not isinstance(value, list) or len(value) != count:
        raise Invalid("invalid vector")
    if not all(type(x) in (int, float) and -1e6 < x < 1e6 for x in value):
        raise Invalid("invalid numeric value")
    return value


def project(surface, kind):
    if surface.get("curve") is not None:
        raise Invalid("curved")
    if surface.get("completedEdges"):
        raise Invalid("completed edges")
    cat = surface.get("category")
    if not isinstance(cat, dict) or list(cat) != [kind]:
        raise Invalid("category mismatch")
    width, height, _ = vector(surface.get("dimensions"), 3)
    mat = vector(surface.get("transform"), 16)
    if not 0.01 < width <= 200 or not 0 < height <= 50:
        raise Invalid("size out of bounds")
    # A column-major rigid transform. Avoid interpreting scaled or tilted data as lengths.
    x, up, z = [mat[i:i+3] for i in (0, 4, 8)]
    if abs(up[1]) < 0.995:
        raise Invalid("tilted")
    if (any(abs(sum(i * j for i, j in zip(a, b)) - expected) > 0.001
            for a, b, expected in ((x,x,1), (up,up,1), (z,z,1), (up,x,0), (up,z,0), (x,z,0)))
            or max(abs(mat[i] - expected) for i, expected in ((3,0), (7,0), (11,0), (15,1))) > 0.001):
        raise Invalid("invalid transform")
    def point(t):
        return {"x": mat[12] + t * x[0], "y": mat[14] + t * x[2]}
    a, b = point(-width / 2), point(width / 2)
    if max(abs(v) for p in [a, b] for v in p.values()) > 10000 or not 0.01 < math.hypot(b["x"]-a["x"], b["y"]-a["y"]) <= 200:
        raise Invalid("invalid projection")
    tag = surface.get("confidence")
    if isinstance(tag, dict) and len(tag) == 1:
        tag = next(iter(tag))
    confidence = tag if tag in ("low", "medium", "high") else "unknown"
    return dict(kind=kind, start=a, end=b, height=height, base=mat[13] - height / 2, confidence=confidence)


def groups(scan):
    for index, piece in enumerate([scan, *scan.get("pieces", [])]):
        if not isinstance(piece, dict) or not isinstance(piece.get("structure"), dict):
            raise Invalid("Missing piece structure.")
        metadata = piece if index else piece.get("beleef", {})
        tracked = metadata.get("trackedLevel") if isinstance(metadata, dict) else None
        stories = {}
        missing = 0
        for kind in GROUPS:
            surfaces = piece["structure"].get(kind + "s", [])
            if not isinstance(surfaces, list):
                raise Invalid("Invalid surface collection.")
            for surface in surfaces:
                if not isinstance(surface, dict) or type(surface.get("story")) is not int:
                    missing += 1
                    continue
                stories.setdefault(surface["story"], []).append((kind, surface))
        yield index, tracked if type(tracked) is int else None, missing, stories


def convert(rows, missing):
    segments, warnings = [], ["Legacy replay of one selected capture only. All measurements and openings need review."]
    dropped = Counter()
    irregular = 0
    for kind, surface in rows:
        try:
            segments.append(project(surface, kind))
            irregular += bool(surface.get("polygonCorners"))
        except Invalid as exc:
            dropped[str(exc)] += 1
    base = min((s["base"] for s in segments if s["kind"] == "wall"), default=None)
    if base is not None:
        for segment in segments:
            segment["base"] -= base
        kept = [s for s in segments if abs(s["base"]) <= 200]
        if len(kept) < len(segments):
            dropped["height offset"] += len(segments) - len(kept)
        segments = kept
    if missing:
        warnings.append(f"{missing} surfaces without a local story were left out of this piece.")
    if irregular:
        warnings.append(f"{irregular} irregular surfaces use bounding dimensions. Check the outline and height.")
    if dropped:
        warnings.append("Excluded surfaces: " + ", ".join(f"{k} ({v})" for k,v in sorted(dropped.items())))
    if base is None:
        warnings.append("No usable wall in this group. Export is disabled.")
    report = dict(input=len(rows), kept=len(segments), kinds=dict(Counter(s["kind"] for s in segments)),
                  rejected=dict(dropped), irregularProfiles=irregular)
    return dict(schema=1, segments=segments, warnings=warnings), report


def run(path, piece=None, story=None, out=None):
    if not ((piece is None and story is None and out is None) or
            (piece is not None and story is not None and out is not None)):
        raise Invalid("Export requires --piece, --story and --out together.")
    scan = load(path)
    summary, chosen = [], None
    for index, tracked, missing, stories in groups(scan):
        review = dict(piece=index, trackedLevelHint=tracked, missingStory=missing, groups=[])
        for level, rows in sorted(stories.items()):
            sample, stats = convert(rows, missing)
            review["groups"].append(dict(story=level, **stats))
            if (index, level) == (piece, story):
                chosen = sample
        summary.append(review)
    if out is not None:
        if chosen is None or not any(s["kind"] == "wall" for s in chosen["segments"]):
            raise Invalid("That piece/story has no usable wall.")
        if len(chosen["segments"]) > 2048:
            raise Invalid("This group exceeds the iPhone limit of 2,048 segments.")
        if out.suffix.lower() != ".json":
            raise Invalid("The output name must end with .json.")
        payload = json.dumps(chosen, allow_nan=False, indent=2) + "\n"
        # Exclusive creation prevents accidental replacement of a source scan.
        with open(out, "x", encoding="utf-8", opener=lambda name, flags: os.open(name, flags, 0o600)) as destination:
            destination.write(payload)
    return summary


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--piece", type=int)
    parser.add_argument("--story", type=int)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(run(args.input, args.piece, args.story, args.out), indent=2))
    except Invalid as exc:
        sys.exit(str(exc))
    except FileExistsError:
        sys.exit("Choose a new output filename. Existing files are never replaced.")
    except (OSError, ValueError, OverflowError):
        sys.exit("Could not process that file. Check format, size and local permissions.")
