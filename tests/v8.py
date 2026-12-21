"""Run native probes against the pinned standard, including capture off/on."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(Path(sys.argv[1]).resolve() / "tools"))
import check_settled as suite

if not __debug__:
    raise RuntimeError("assertions required")
expected = [list(map(int, s.split())) for s in (suite.STANDARD / "counts-v8.txt").read_text().splitlines()]
probe = subprocess.check_output(["moc", "-r", HERE / "Counts.mo"], text=True)
rows = [json.loads(line) for line in probe.splitlines()]
assert rows == expected * 2 + [[0]*10]*6, rows

# Validate raw checkpoints first. Core serializes version and edge IDs as
# decimal strings. Convert only these identifiers for the frame fingerprint.
native_frames = suite.frames


def frames(case, history, roots):
    result = native_frames(case, history, roots)
    for frame in result:
        frame["root"][2] = str(frame["root"][2])
        for row in frame["rows"].values():
            for key in ("before", "after"):
                if row[key] is not None:
                    row[key][2] = str(row[key][2])
        frame["actions"] = {str(k): v for k, v in frame["actions"].items()}
    return result


suite.frames = frames
commands = {"motoko": ([sys.executable, HERE / "settled.py"], HERE)}
fixtures = json.loads((suite.STANDARD / "checkpoints-v8.json").read_text())
with tempfile.TemporaryDirectory() as tmp:
    for case, plan in [("QuickHull", suite.quick_hull), ("mergeSort", suite.merge_sort),
                       ("control", suite.long_value)]:
        actual = suite.run(case, plan, commands, Path(tmp))
        assert actual == fixtures[case], (case, [k for k in actual if actual[k] != fixtures[case][k]])
