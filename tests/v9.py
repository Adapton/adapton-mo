"""Run the native Motoko graph with observers and with explicit v9 demands."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
plan = json.loads((Path(sys.argv[1]) / 'experiments/standing/observer.json').read_text())
setup = """
import A "../src/lib";
import P "mo:⛔";
func emit(part : A.Part, record : Text) { P.debugPrint(debug_show(part) # record) };
let graph = A.Engine<Nat>(func(a,b) = a == b, A.decimal, ?emit);
let g = graph.standingGroup();
let h = graph.standingGroup();
graph.put("branch",1);
graph.put("left-input",2);
graph.put("right-input",2);
ignore graph.thunk("pick-input","pick",func() =
  graph.get(if (graph.get("branch")==1) "left-input" else "right-input"));
ignore graph.thunk("left-root","plus",func() = graph.force("pick-input")+1);
ignore graph.thunk("right-root","times",func() = graph.force("pick-input")*2);
"""


def run(source, failure=False):
    with tempfile.NamedTemporaryFile(dir=here, mode="w", suffix=".mo") as file:
        file.write(setup + source)
        file.flush()
        p = subprocess.run(["moc", "-r", file.name], text=True, capture_output=True)
        if failure:
            assert p.returncode and 'first failure' in p.stderr, p.stderr
            assert 'later root ran' not in p.stdout
        elif p.returncode:
            raise RuntimeError(p.stderr)
        return p.stdout.splitlines()


def replay(steps, auto, mode):
    lines = []
    for step in steps:
        op, *args = step['command']
        demands = step['demands']
        if op == 'put':
            cmd = f'graph.put("{args[0]}",{int(args[1])});'
        elif not auto or op == 'force':
            cmd = ' '.join(f'assert (graph.force("{r}") == {v});' for r, v in demands)
        elif op == 'observe':
            group, handle, root = args
            cmd = f'let reg_{handle} = {group}.observe("{root}");'
        elif op == 'stabilize':
            cmd = f'{args[0]}.stabilize();'
        elif op == 'release':
            cmd = f'reg_{args[0]}.release();'
        else:
            assert op == 'value'
            value = 'null' if step['error'] else '?' + str(demands[0][1])
            cmd = f'assert (reg_{args[0]}.value() == {value});'
        if op == 'stabilize' and mode == 'span':
            cmd = f'graph.timed<()>("{args[0]}",func() {{ {cmd} }});'
        lines.append(cmd)
        if demands and mode == 'capture':
            lines.append(f'P.debugPrint(debug_show(graph.checkpoint("{demands[-1][0]}")));')
        lines.append('P.debugPrint("counts " # debug_show(graph.countsV8()));')
    trace = run('\n'.join(lines))
    assert sum(s.startswith('counts ') for s in trace) == len(steps)
    return trace


if not __debug__:
    raise RuntimeError("assertions required")
failure = """
ignore graph.thunk("bad","bad",func() : Nat {
  if (graph.get("branch")==0) P.trap("first failure");
  1
});
ignore graph.thunk("later","later",func() : Nat {
  if (graph.get("branch")==0) P.debugPrint("later root ran");
  2
});
"""
for case in ['graph.put("branch",0); ignore g.observe("bad");',
             'let a = g.observe("bad"); graph.put("branch",0); ignore a.value();',
             'ignore g.observe("bad"); ignore g.observe("later"); graph.put("branch",0); g.stabilize();']:
    run(failure + case, failure=True)
for script in plan['scripts']:
    for mode in ['plain', 'capture', 'span']:
        steps = script['steps']
        assert len(steps) == 36
        assert replay(steps, True, mode) == replay(steps, False, mode), mode
        print("Matched", len(steps), "boundaries in", mode)
