"""Replay the two v9 checker programs with and without Standing."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

if not __debug__:
    raise RuntimeError("assertions required")
here = Path(__file__).resolve().parent
root = Path(sys.argv[1]).resolve()
sys.path.insert(0, str(root / "tools"))
import typecheck_ref

# Keep the schedules in sync with experiments/standing/mixed.py.
standard=next(e for e in json.loads((root/'experiments.json').read_text()) if e['name']=='typecheck')
assert standard['edits']==[[0,'same'],[0,'new'],[0,'orig'],[4,'new'],[4,'orig'],[7,'same'],[7,'new']]
large=dict(shape='large',n=16,k=2,edits=standard['edits']+[[15,'new'],[0,'new'],[15,'orig'],[0,'orig'],[7,'orig']])
policies=['closed','occasional','always','early','pause']

def schedule(ex,policy,verify):
    rows=[]
    active=True
    for i in range(len(ex['edits'])+1):
        def emit(cmd):
            rows.append((i,cmd))
        if i==0:
            emit('observe')
        else:
            if policy=='pause' and i==3:
                emit('release')
                active=False
            j,k=ex['edits'][i-1]
            emit(f'edit {j} {k}')
            if policy=='early' and i in (2,5,7,10):
                emit('panel')
            emit('batch')
            if policy=='pause' and i==6:
                emit('observe')
                active=True
        if active and verify:
            emit('inspect')
        if policy=='always' or (policy in ('occasional','pause') and i in (0,2,5,7,10)) or (policy=='early' and i==0):
            emit('panel')
    return rows


def plans():
    for ex in (standard, large):
        answers = typecheck_ref.expected(ex)
        for policy in policies:
            for verify in (False, True):
                commands = schedule(ex, policy, verify)
                expected = [answers[i] for i, cmd in commands if cmd in ('panel', 'inspect')]
                yield ex, policy, [cmd for _, cmd in commands], expected


def run(ex, commands, automatic):
    edits = ','.join(f'({i},"{k}")' for i,k in ex['edits'])
    cmds = json.dumps([cmd.split()[0] for cmd in commands])
    big = json.dumps(ex['shape']=='large')
    with tempfile.NamedTemporaryFile(dir=here, mode='w', suffix='.mo') as f:
        f.write('import T "Typecheck";\n')
        f.write(f'T.replay({ex["n"]},{ex["k"]},[{edits}],{big},{cmds},{json.dumps(automatic)});')
        f.flush()
        p = subprocess.run(['moc','-r',f.name], text=True, capture_output=True)
        if p.returncode:
            raise RuntimeError(p.stderr)
        return p.stdout


for ex, policy, commands, expected in plans():
    trace = run(ex, commands, True)
    assert [json.loads(s[4:]) for s in trace.splitlines() if s.startswith('OUT ')] == expected, policy
    assert trace == run(ex, commands, False), policy
    print(ex['shape'], policy, len(commands), flush=True)
