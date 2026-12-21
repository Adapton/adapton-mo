"""Feed the upstream commands to Motoko. Only demultiplex its JSON output."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

plan, dest, mode = sys.argv[1:]
commands = [line.split() for line in Path(plan).read_text().splitlines()]
with tempfile.NamedTemporaryFile(mode="w", suffix=".mo", dir=Path(__file__).parent) as source:
    source.write('import S "Settled";\n')
    source.write(f'S.run({json.dumps(commands)}, {str(mode == "on").lower()});\n')
    source.flush()
    output = subprocess.check_output(["moc", "-r", source.name], text=True)
history = {"events": [], "edges": [], "nodes": []}
streams = {"E": "events", "N": "nodes", "D": "edges", "K": "checkpoints"}
pending = ""
for line in output.splitlines():
    if line.startswith("+"):
        pending += line[1:]
        continue
    tag, record = (pending + line).split(" ", 1)
    pending = ""
    if tag in ("OUT", "COUNTS"):
        print(tag, record)
    else:
        history.setdefault(streams[tag], []).append(json.loads(record))
assert not pending
Path(dest).write_text(json.dumps(history))
