"""Compile each experiment with its inputs, run via WASI and check upstream."""
import json
import pathlib
import subprocess
import sys
import tempfile

import wasmtime as wasm

HERE = pathlib.Path(__file__).resolve().parent


def program(ex):
    name, n, k = ex["name"], ex["n"], ex["k"]
    if name == "mergesort":
        return "Merge", f'{n},{k},{ex["seed"]},{ex["sticky_above"]},{ex["removals"]}'
    edits = [(int(i), str(v)) for i, v in ex["edits"]]
    arg = "[" + ",".join(f"({i},{json.dumps(v)})" for i, v in edits) + "]"
    if name == "typecheck" and ex["shape"] == "small":
        return "Typecheck", f"{n},{k},{arg}"
    if name in ("listtree-list", "listtree-tree", "mergesort-list", "mergesort-tree"):
        tree = str(ex["mode"].endswith("tree")).lower()
        sorting = str(ex["mode"].startswith("sort-")).lower()
        return "ListTree", f'{sorting},{tree},{n},{k},{ex["seed"]},{arg}'
    raise ValueError(name)


def run(ex, d):
    driver, args = program(ex)
    evaluate(driver, args, d)


def portable_batch(dirs):
    for d in dirs:
        evaluate("Portable", json.dumps((d / "program").read_text()), d)


def execute(driver, args, d, entry="run"):
    binary = d / "experiment.wasm"
    with tempfile.NamedTemporaryFile(mode="w", suffix=".mo", dir=HERE) as src:
        src.write(f'import Experiment "{driver}";\nExperiment.{entry}({args});\n')
        src.flush()
        subprocess.run(["moc", "-wasi-system-api", "-o", binary, src.name], check=True)
    config = wasm.Config()
    config.cranelift_opt_level = "none"
    engine = wasm.Engine(config)
    module = wasm.Module.from_file(engine, binary)
    linker = wasm.Linker(engine)
    linker.define_wasi()
    store = wasm.Store(engine)
    wasi = wasm.WasiConfig()
    wasi.stdout_file = str(d / "records")
    store.set_wasi(wasi)
    module_instance = linker.instantiate(store, module)
    module_instance.exports(store)["_start"](store)


def evaluate(driver, args, d):
    execute(driver, args, d)
    # Only demultiplex the streams. Record fields and order come from Motoko.
    streams = {"E": "events", "N": "nodes", "D": "edges"}
    history = {key: [] for key in streams.values()}
    with (d / "records").open() as records, (d / "motoko.out").open("w") as out:
        pending = ""
        for line in records:
            if line.startswith("+"):
                pending += line[1:].rstrip("\n")
                continue
            line = pending + line
            pending = ""
            if line.startswith("OUT "):
                out.write(line)
            else:
                tag, record = line.split(" ", 1)
                history[streams[tag]].append(json.loads(record))
        if pending:
            raise ValueError("truncated output")
    (d / "motoko.json").write_text(json.dumps(history))


def main(repo, *names):
    root = pathlib.Path(repo).resolve()
    sys.path.insert(0, str(root / "tools"))
    import compare
    compare.IMPLS = ("motoko",)
    seen = set()
    failed = False
    experiments = json.loads((root / "experiments.json").read_text())
    if (root / "standard" / "VERSION").read_text().strip() != "9":
        sys.exit("Expected consensus v9")
    else:
        required = {
            "typecheck": ("typecheck", None),
            "typecheck-rename-8": ("rename", None),
            "typecheck-rename-17": ("rename", None),
            "typecheck-scope": ("scope", None),
            "listtree-list": ("listtree", "list"),
            "listtree-tree": ("listtree", "tree"),
            "mergesort-list": ("listtree", "sort-list"),
            "mergesort-tree": ("listtree", "sort-tree"),
        }
        actual = {e["name"]: (e["kind"], e.get("mode")) for e in experiments}
        if len(actual) != len(experiments) or not required.items() <= actual.items():
            sys.exit("Incomplete, duplicate or misconfigured v9 experiments")

    for ex in experiments:
        name = ex["name"]
        if names and name not in names:
            continue
        seen.add(name)
        if ex["kind"] in ("rename", "scope"):
            continue
        with tempfile.TemporaryDirectory() as tmp:
            run(ex, pathlib.Path(tmp))
            ok, report, summary = compare.against_standard(ex, tmp, str(root / "standard"))
            print(report, flush=True)
            failed |= not ok or summary.get("motoko") != "agrees"
    import portable
    portable.verify("motoko", portable_batch, names)
    return failed or not seen or bool(set(names)-seen)


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
