# Inspect an earlier scan locally

The optional Python utility reads one version 1 `.beleefscan` package, or the original extracted `scan.json`. Run these commands in the new project folder with Python 3.9 or newer. No packages, keys or network services are required.

## Choose a single part

```sh
python3 -B Checks/replay.py "/path/to/original.beleefscan"
```

Review the summary for each `piece` and local `story`. Piece 0 is the main RoomPlan structure. Additional parts start at 1. Each part has its own coordinate system. A local story of 0 can appear on more than one physical level. Treat `trackedLevelHint` as unconfirmed information from the previous app.

Choose a part and story explicitly, then create a new file. The numbers below select the main part and its local story 0.

```sh
python3 -B Checks/replay.py "/path/to/original.beleefscan" --piece 0 --story 0 --out part-0.json
```

Use the app's geometry import with the resulting JSON on the intended floor of a **test project**. Keep each piece separate. Pair any comparison or correction with independent measurements or site observations. The output contains no property name, media, scan identifiers, room names or recorded conditions. Floor geometry can itself identify a home. Keep these files private.

## What it preserves

The converter projects a straight vertical surface's two measured ends onto the X/Z plane in metres. It retains its reported category, dimensions and confidence. Height offsets use the lowest retained wall bottom as a common reference. An irregular profile uses its recorded bounding dimensions and gets a warning. A RoomPlan window remains a suggestion to inspect. The converter does not confirm glass, complete missing edges, infer a room boundary, align captures, create levels or assign evidence to rooms.

Summary counts refer to surface observations. Multiple pieces may observe the same physical wall. The projected drawing can contain gaps, duplicates and sensor errors. Curved, tilted, completed-edge, invalid or out-of-range surfaces are excluded with counts. A surface with no local story is counted separately and omitted. A group without a usable wall cannot be exported. The export refuses more than 2,048 segments and never overwrites an existing file.

The reader supports the observed version 1 envelope with its files dictionary last. It opens the source read-only, scans past the media values and decodes only `scan.json`. The limits are 2 GiB for the package and 24 MiB for decoded JSON. Other layouts may be rejected. Work with your own trusted local exports.

## Checks run during development

```sh
python3 -B Checks/test_replay.py
python3 -B Checks/check_legacy_samples.py "/path/to/A.beleefscan" "/path/to/B.beleefscan" "/path/to/C.beleefscan"
```

All nine synthetic Python tests passed. The optional fixture check passed with the three supplied packages in aggregate. The fixture files and their geometry are omitted from the source archive. The second command needs those same three files, in any order. It creates seven temporary exports and removes them after checking their structure.

| Source | Segments by piece | Wall | Door | Window | Opening | Irregular profiles | Rejected |
|---|---|---:|---:|---:|---:|---:|---:|
| A | 15, 42, 10 | 48 | 7 | 9 | 3 | 4 | 0 |
| B | 60, 59 | 85 | 17 | 15 | 2 | 0 | 0 |
| C | 19, 8 | 22 | 3 | 2 | 0 | 2 | 0 |
| Total | 213 | 155 | 27 | 26 | 5 | 6 | 0 |

These Python results establish the converter's ability to read, separate and export the observed records. They do not measure iPhone capture quality, validate the Swift renderer, identify actual room boundaries, establish that any detected window exists, or test inspection accuracy.
