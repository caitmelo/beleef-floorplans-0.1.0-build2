#!/usr/bin/env python3
"""Locally replay the three known v1 regression fixtures. Inputs are never bundled."""
import argparse
from collections import Counter
import json
import math
from pathlib import Path
import tempfile

import replay


def check(paths):
    expected = {(15, 42, 10): 4, (60, 59): 0, (19, 8): 2}
    totals = Counter()
    with tempfile.TemporaryDirectory() as temp:
        for i, path in enumerate(paths):
            results = replay.run(path)
            counts, profiles = [], 0
            for piece in results:
                if piece["missingStory"] or [g["story"] for g in piece["groups"]] != [0]:
                    raise replay.Invalid("Unexpected local story assignment.")
                group = piece["groups"][0]
                if group["input"] != group["kept"] or group["rejected"]:
                    raise replay.Invalid("A fixture changed or filtered out a surface.")
                out = Path(temp) / f"{i}-{piece['piece']}.json"
                replay.run(path, piece["piece"], group["story"], out)
                doc = json.loads(out.read_text())
                if set(doc) != {"schema", "segments", "warnings"} or doc["schema"] != 1 or not doc["warnings"]:
                    raise replay.Invalid("Expected geometry and an uncertainty warning.")
                counts.append(len(doc["segments"]))
                profiles += group["irregularProfiles"]
                for line in doc["segments"]:
                    if set(line) != {"kind", "start", "end", "height", "base", "confidence"}:
                        raise replay.Invalid("Unexpected segment fields.")
                    delta = [line["end"][c] - line["start"][c] for c in ("x", "y")]
                    if not 0.01 < math.hypot(*delta) <= 200:
                        raise replay.Invalid("Unexpected projected length.")
                    totals[line["kind"]] += 1
            if expected.pop(tuple(counts), None) != profiles:
                raise replay.Invalid("Unexpected sample structure.")
    if expected or totals != Counter(wall=155, door=27, window=26, opening=5):
        raise replay.Invalid("Unexpected surface counts.")
    print("Passed. 3 packages, 7 independent exports, 213 observations, 0 rejected, 6 irregular profiles.")
    print("Geometry extraction only. No spatial, label or measurement accuracy was tested.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fixtures", nargs=3, type=Path)
    args = parser.parse_args()
    try:
        check(args.fixtures)
    except replay.Invalid as exc:
        parser.exit(1, str(exc) + "\n")
    except (OSError, ValueError, OverflowError):
        parser.exit(1, "Could not process all fixtures locally. Check inputs and local permissions.\n")
