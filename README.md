# adapton-mo

A Motoko library for named incremental computation. A graph lives in a
single `Engine<V>`. Use a variant for `V` when the graph contains several
kinds of values. The library needs only the compiler's primitive module.

```motoko
import A "src/lib";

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

## Checks

Tested with Motoko 2.3.1, Python 3.12 and Wasmtime 51.0.0 on Linux.

```sh
git clone https://github.com/Adapton/adapton-consensus.git ../consensus
git -C ../consensus checkout db1d6eec3a7b597cdb40956d34e5b89cebe279af
python3 -m pip install wasmtime==51.0.0
moc -r tests/Smoke.mo
python3 tests/check.py ../consensus
```

The adapter generates a small entry point from the upstream experiment
parameters, compiles it to WASI WebAssembly and runs it locally. It rejoins
fragments from the bounded debug printer and groups the Motoko JSON records
by part. The upstream checker compares the outputs and normalized histories.
It selects Motoko in memory. The experiments receive no expected histories.
CI follows `consensus-ref`. Initial validation used standard v4 at
`db1d6eec3a7b597cdb40956d34e5b89cebe279af`.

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

## Consensus v4

Version 4 checks five experiments. The two tree-based sorts replace the
original linear-scan merge sort, which remains available for v3. In
`mergesort-tree` and `mergesort-list`, the reduction sorts each leaf
chunk and lazily merges the two streams at each separator. Both modes
apply the same 24 edits. One edits the input tree directly and the other
edits the list that feeds it. The checker compares all 25 outputs per
mode, the full normalized history, span placement and operation counts.

CI follows `consensus-ref`. While that checkout is v3, a second step
checks all five experiments at the pinned v4 revision above.
