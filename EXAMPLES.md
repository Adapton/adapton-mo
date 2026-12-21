# Follow a type error through three edits

Run this small example from the repository root. It uses the same checker as the standard’s `typecheck` experiment with the first three edits. Eight pairs give sixteen definitions. Each `b` uses its corresponding `a` and the preceding `b`, starting with zero.

```sh
moc -r tests/TypeDemo.mo | grep '^OUT '
```

Read the first two entries of each answer. The checker encodes each definition as `100 × type code + error count`. Int has code 0 and Float has code 1.

| Demand | Definition of `a0` | `a0`, `b0` | What changed |
|---|---|---|---|
| Initial | `0` | `0, 0` | Both are integers. |
| Same type | `0 + 1000` | `0, 0` | The expression changed, but its type stayed Int. |
| New type | `1.5` | `100, 1` | Integer addition flags the Float operand. Its result is still Int. |
| Restore | `0` | `0, 0` | The error disappears. |

The command filters the history stream down to the answers. The [WASI adapter](tests/check.py) saves all three history streams during agreement testing.

## Read the implementation

Follow `find` through the branch and bucket cases. Each `getAt` selects the observation the definition actually needs.

- [Type checker and hash trie](tests/Typecheck.mo)
- [Driver](tests/check.py)
- [List trees and merge sort](tests/ListTree.mo)
- [Chunking and trie grid](tests/Portable.mo)
- [QuickHull and mergeSort checkpoint driver](tests/Settled.mo)
- [Agreement runner](tests/check.py)
- [Merge sort](tests/Merge.mo) · [Counter probe](tests/Counts.mo)

The checkpoint driver executes bounded plans. QuickHull removes point 6 and restores it. The sort changes one key and restores it. Check [the settled frames](https://github.com/Adapton/adapton-consensus/blob/v8/standard/settled-v8.md) to see why a new version can still contain an equal value.

The [shared manifest](https://github.com/Adapton/adapton-consensus/blob/v8/experiments.json) also covers two rename workloads and scope changes. The [trie grid](https://github.com/Adapton/adapton-consensus/blob/v8/standard/general-chunking.md) varies the chunk boundaries and the branching layout. [Watch type checking after an edit](https://adapton.github.io/adapton-reports/026/#movie).
