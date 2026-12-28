# adapton-mo

Version 0.3.0 supports [Adapton standard v9](https://github.com/Adapton/adapton-consensus/blob/v9/standard/standing-v9.md) with Standing Demand, direct repair counters and settled checkpoints. A graph lives in a
single `Engine<V>`. Use a variant for `V` when the graph contains several
kinds of values. The library needs only the compiler's primitive module.

```motoko
import A "mo:adapton";

let g = A.Engine<Nat>(func(a,b) = a == b, A.decimal, null);
let x = g.cell("x", 20);
let twice = g.thunk("double", x, func() = 2 * g.get(x));
assert g.force(twice) == 40;
g.put(x, 21);
assert g.force(twice) == 42;
```

The constructor takes equality, a value renderer, and an optional history
sink. The sink receives a part tag (`#events`, `#nodes`, or `#edges`) and a
complete JSON record. Preserve order within each stream. Passing `null`
disables logging. `counts()` reports puts, gets, forces, misses,
re-evaluations and reuses. `timed` records a span and count deltas.

Use `getAt` for total, pure projections and `get` for full reads.
`peek` and `poke` are untracked observation and instrumentation operations.
`within` scopes allocations. The text returned from a cell or thunk
allocation is its resolved name. Reserve parentheses for scope composition.
Keep the kind and type of each name consistent. A thunk's explicit key
must distinguish different bodies and varying captures under that name.
Use immutable values with structural equality. Keep evaluation synchronous
and deterministic. The engine traps on cycles and invalid reads.

## Use with Mops

To install from the registry once published, run `mops add adapton@0.3.0`.
For a pinned source install, check out `v0.3.0` alongside your project and add
`adapton = "../adapton-mo"` under `[dependencies]` in your project’s
`mops.toml`. Run `mops install`. The module import above
also works with the direct compiler mapping below.

To check a release from this repository, run `mops publish --dry-run`.
The package test runs the example above. The separate consensus tests cover
the complete histories. See [the test workflow](https://github.com/Adapton/adapton-mo/blob/main/.github/workflows/consensus.yml).

## Install from source

For a local checkout, use the package mapping below and
`import A "mo:adapton"` in your program.

```sh
git clone --branch v0.3.0 --depth 1 https://github.com/Adapton/adapton-mo.git adapton-mo
moc --package adapton adapton-mo/src --check Main.mo
```

## Crossover plots

For 32,768 values and 16 edits, the DCG ran 3.48× as fast as repeated sorting for **full output**
(79.70 vs 277.50 ms). Requesting just the first 256 took 15.60 ms.

Each point includes the initial demand and all subsequent edits and demands.
The dashed orange line sorts the whole input from scratch each time.
Solid blue lines use the demanded computation graph (DCG). Lines connect
measured medians. The vertical scale varies by panel.

| 4,096 values | 8,192 values |
|---|---|
| ![4,096 values](bench/4096.svg) | ![8,192 values](bench/8192.svg) |
| **16,384 values** | **32,768 values** |
| ![16,384 values](bench/16384.svg) | ![32,768 values](bench/32768.svg) |

The first three result columns give the earliest **measured edit count**
at which the median DCG time beats a full sort and stays ahead at every
later sample. Zero includes the initial build. A dash means no sustained
crossover through edit 16. The last four columns are total milliseconds at edit 16.

| Values | First 256 | First 10% | All | Sort ms | 256 ms | 10% ms | All ms |
|---:|---:|---:|---:|---:|---:|---:|---:|
| 4,096 | 0 | 0 | 1 | 30.82 | 4.35 | 4.56 | 10.44 |
| 8,192 | 0 | 1 | 1 | 70.78 | 6.84 | 8.44 | 21.99 |
| 16,384 | 0 | 1 | 1 | 137.72 | 10.80 | 17.68 | 40.61 |
| 32,768 | 0 | 1 | 1 | 277.50 | 15.60 | 33.24 | 79.70 |

This [benchmark](bench/) uses a balanced merge tree with 256-value leaves.
It follows the [Rust crossover plots](https://github.com/Adapton/adapton-rs#crossover-plots)
in presentation. The fixed blocks and point replacements differ from report 94
and the shared consensus experiments. Prefix comparisons combine reduced demand
and reuse. Only the full-output comparison asks both strategies for the same result.

<details>
<summary>Method, raw timings and reproduction</summary>

Each leaf sorts its block. Each internal thunk merges up to the requested
prefix length. Each edit replaces one block with a copy whose first value is
a new minimum. This changes every requested prefix. The baseline uses
bottom-up array merge sort. Both start with prepared blocks and edits.
Timing includes applying edits and retaining each output, excludes input
generation and verification, and uses history off. Every prefix was checked
element for element against the corresponding fresh sort after timing.

For each size, [the runner](bench/run.py) discards one warm-up round and measures
five seeds (11–15), rotating strategy order and shuffling checkpoints.
Each checkpoint starts a fresh graph. Input values follow the Park–Miller
recurrence (multiplier 48271). Edit i, starting at zero, writes −i−1 to
block (11 + 37i) modulo the block count. The 10% demand rounds down.
[Raw nanoseconds](bench/samples.csv) include runtime and GC noise.
The host times paired WASI output markers. This includes marker overhead and excludes compilation and instantiation. These are local Wasm timings, not canister instruction costs.

Measured on a shared Linux Xeon Platinum 8573C host with moc 2.3.1 and Wasmtime 51.0.0.
Use these results for comparisons within this port. Near ties can change
across runs. From the repository root, with Python 3.12 available, run

```sh
python3 -m pip install wasmtime==51.0.0
python3 bench/run.py python3 bench/main.py
python3 bench/plot.py
```

The plot script regenerates the SVGs and prints the replacement table rows.
</details>

## Checks

CI uses [`consensus-ref`](consensus-ref) to select the [adapton-consensus](https://github.com/Adapton/adapton-consensus) checkout.
Run the shared experiments with that checkout to reproduce the check. The checker compares
outputs with fresh computations and normalized DCG histories with the standard.
Timing and crossover points are measured separately.

This port is a **Secondary** member. Once the Core implementations agree on a change,
Secondary ports can advance independently by updating their reference and rerunning the checks.
See the [adoption process](https://github.com/Adapton/adapton-consensus/blob/main/WORKFLOW.md) and [member status](https://github.com/Adapton/adapton-consensus/blob/main/members.json).

Tested with Motoko 2.3.1, Python 3.12 and Wasmtime 51.0.0 on Linux.

```sh
git clone https://github.com/Adapton/adapton-consensus.git ../consensus
git -C ../consensus checkout "$(cat consensus-ref)"
python3 -m pip install wasmtime==51.0.0
moc -r tests/Smoke.mo
python3 tests/check.py ../consensus
```

The adapter generates a small entry point from the upstream experiment
parameters, compiles it to WASI WebAssembly and runs it locally. It rejoins
fragments from the bounded debug printer and groups the Motoko JSON records
by part. The upstream checker compares the outputs and normalized histories.
It selects Motoko in memory. The experiments receive no expected histories.

The driver covers the small type-checking workload, balanced chunk merge
sort and both list-tree edit paths with and without sorting. The engine is an in-memory research
implementation. It does not provide stable upgrade storage, distributed
execution, graph garbage collection or a deployed canister. The WASI
harness measures semantic agreement, not canister cost.

The algorithms are adapted to Motoko from
[adapton-ml](https://github.com/Adapton/adapton-ml),
[adapton-rkt](https://github.com/Adapton/adapton-rkt) and the
[shared drivers](https://github.com/Adapton/adapton-consensus).
Apache-2.0, see LICENSE.

## Standard v8

`countsV8()` snapshots the ten [direct counters](https://github.com/Adapton/adapton-consensus/blob/v8/standard/counts-v8.md).
`counts()` and timed spans retain their original six positions. Use
`resetCounts()` between windows. For timing alone call `setCounting(false)`
before the first operation on an engine with no sink.

With a history sink, call `checkpoint(root)` just after `force(root)`.
Append the returned JSON object to a separate `checkpoints` array alongside
events, nodes and edges. Each root has its own previous snapshot. Comparisons
use the engine's equality on complete stored values. Keep them immutable.
Without a sink, checkpoint capture returns `null`.

Run `python3 tests/v8.py ../consensus` with the standard checked out at v9.

## Standing Demand (v9)

Create a group with `let g = engine.standingGroup()`. In the editor, `let h = g.observe(root)` forces a named thunk immediately. After edits, `g.stabilize()` forces live registrations in order, including duplicates. `h.value()` forces the root even before stabilization and returns `null` after `h.release()`. Release is idempotent and ordinary `engine.force(root)` still works. Start a fresh session after a failed demand.

[Replay](tests/v9.py) compares both [v9 scripts](https://github.com/Adapton/adapton-consensus/tree/v9/experiments/standing) to ordinary forces.
