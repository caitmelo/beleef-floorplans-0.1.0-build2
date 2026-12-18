"""Offline tests for replay.py. Run with python3 -B Checks/test_replay.py."""
import base64
import json
import math
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import replay


def surface(kind="wall", story=0, **changes):
    value = dict(story=story, dimensions=[4.0, 2.8, 0.0],
                 category={kind: {}}, confidence={"high": {}},
                 transform=[0,0,-1,0, 0,1,0,0, 1,0,0,0, 12,5,8,1])
    return {**value, **changes}


class ReplayTests(unittest.TestCase):
    def setUp(self):
        tmp = TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.source = Path(tmp.name) / "test.beleefscan"
        self.out = Path(tmp.name) / "sample.json"
        self.doc = dict(beleef={"trackedLevel": 12, "private": "private-example"},
                        structure={"walls": [surface(), surface(story=-1)]},
                        pieces=[dict(trackedLevel=4, structure={"walls":[surface(story=0, dimensions=[7,2,0])]})])
        self.write()

    def write(self):
        data = base64.b64encode(json.dumps(self.doc).encode()).decode()
        package = dict(format="beleef-scan", version=1,
                       files={"private/private-example": "media-is-not-decoded",
                              "scan.json": data, "movie.mov": "private-example"})
        self.source.write_text(json.dumps(package).replace("/", "\\/"))

    def test_archive_metadata_and_one_selected_piece(self):
        before = self.source.read_bytes()
        with patch("replay.base64.b64decode", wraps=base64.b64decode) as decoder:
            report = replay.run(self.source, 1, 0, self.out)
            self.assertEqual(decoder.call_count, 1, "Only scan.json should be decoded")
        self.assertEqual([s["trackedLevelHint"] for s in report], [12, 4])
        self.assertEqual([s["story"] for s in report[0]["groups"]], [-1, 0])
        result = json.loads(self.out.read_text())
        self.assertEqual(set(result), {"schema", "segments", "warnings"})
        self.assertEqual(result["schema"], 1)
        self.assertEqual(len(result["segments"]), 1)
        segment = result["segments"][0]
        self.assertEqual(set(segment), {"kind", "start", "end", "height", "base", "confidence"})
        self.assertEqual(segment["start"], {"x":12.0, "y":11.5})
        self.assertEqual(segment["end"], {"x":12.0, "y":4.5})
        self.assertEqual(segment["base"], 0)
        self.assertNotIn("private-example", self.out.read_text() + json.dumps(report))
        self.assertEqual(self.source.read_bytes(), before)

    def test_explicit_piece_and_local_story_required(self):
        with self.assertRaises(replay.Invalid):
            replay.run(self.source, out=self.out)
        with self.assertRaises(replay.Invalid):
            replay.run(self.source, 1, 4, self.out)  # trackedLevel is never a story selector
        self.assertFalse(self.out.exists())

    def test_unknown_local_story_never_becomes_ground(self):
        self.doc["structure"]["walls"].append(surface(story=None))
        self.write()
        report = replay.run(self.source, 0, 0, self.out)
        self.assertEqual(report[0]["missingStory"], 1)
        self.assertEqual(len(json.loads(self.out.read_text())["segments"]), 1)
        self.assertIn("without a local story", self.out.read_text())

    def test_output_is_never_overwritten(self):
        self.out.write_text("keep this")
        with self.assertRaises(FileExistsError):
            replay.run(self.source, 0, 0, self.out)
        self.assertEqual(self.out.read_text(), "keep this")
        infile = self.source.with_suffix(".json")
        infile.write_text(json.dumps(self.doc))
        with self.assertRaises(FileExistsError):
            replay.run(infile, 0, 0, infile)
        self.assertEqual(json.loads(infile.read_text()), self.doc)

    def test_duplicate_and_invalid_archives_fail_closed(self):
        for data in [b"", b'{"format":"beleef-scan","version":2,"files":{"scan.json":"e30="}}',
                     b'{"format":"beleef-scan","version":1,"files":{"scan.json":"e30=","scan.json":"e30="}}',
                     b'{"format":"beleef-scan","version":1,"files":{"scan.json":"broken-base64"}}']:
            with self.subTest(data=data):
                self.source.write_bytes(data)
                with self.assertRaises(replay.Invalid):
                    replay.run(self.source)

    def test_curves_outliers_and_inferred_edges_stay_out(self):
        rows = [("wall", s) for s in [
            surface(), surface(curve={"radius":10}), surface(completedEdges=["right"]),
            surface(dimensions=[0,2,0]), surface(dimensions=[math.inf,2,0]),
            surface(transform=[1, 0]), surface(transform=[0]*16), surface("door")
        ]]
        result, stats = replay.convert(rows, 0)
        self.assertEqual(len(result["segments"]), 1)
        self.assertEqual(sum(stats["rejected"].values()), len(rows) - 1)
        self.assertEqual(stats["rejected"]["curved"], 1)
        self.assertEqual(stats["rejected"]["completed edges"], 1)
        self.assertIn("Excluded surfaces", " ".join(result["warnings"]))

    def test_window_retains_offset_and_unknown_confidence(self):
        window = surface("window", confidence={"unrecognized": {}}, dimensions=[1.8,1.2,0])
        rows = [("wall", surface(polygonCorners=[[1, 2, 0]])), ("window", window)]
        result, stats = replay.convert(rows, 0)
        self.assertEqual(stats["irregularProfiles"], 1)
        self.assertIn("bounding dimensions", " ".join(result["warnings"]))
        self.assertAlmostEqual(result["segments"][1]["base"], 0.8)
        self.assertEqual(result["segments"][1]["confidence"], "unknown")
        self.assertEqual(result["segments"][1]["kind"], "window")

    def test_oversized_group_rejected_without_truncation(self):
        self.doc["structure"]["walls"] = [surface()] * 2049
        self.write()
        with self.assertRaises(replay.Invalid):
            replay.run(self.source, 0, 0, self.out)
        self.assertFalse(self.out.exists())

    def test_no_wall_no_export(self):
        self.doc["structure"] = {"doors":[surface("door")]}
        self.write()
        with self.assertRaises(replay.Invalid):
            replay.run(self.source, 0, 0, self.out)
        self.assertFalse(self.out.exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
