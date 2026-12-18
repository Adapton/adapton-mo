import A "../src/lib";
import P "mo:⛔";

type V = { #pair : (Nat,Nat); #nat : Nat };
func number(v : V) : Nat {
  let (#nat n) = v else P.trap("expected natural");
  n
};
func first(v : V) : V {
  let (#pair(x,_)) = v else P.trap("expected pair");
  #nat x
};
func check(sink : ?A.Sink) {
  let g = A.Engine<V>(func(a,b) = a == b,func x = debug_show x,sink);
  let x = g.cell("input",#pair(2,0));
  var reads = 0;
  var renders = 0;
  let parity = g.thunk("parity",x,func() {
    reads += 1;
    #nat(number(g.getAt(x,first,"first")) % 2)
  });
  let y = g.thunk("result",parity,func() {
    renders += 1;
    #nat(10 + number(g.force(parity)))
  });
  assert g.force(y) == #nat 10;
  g.put(x,#pair(2,1));
  assert g.force(y) == #nat 10 and reads == 1;
  g.put(x,#pair(4,1));
  assert g.force(y) == #nat 10 and reads == 2 and renders == 1;
  g.put(x,#pair(5,1));
  assert g.force(y) == #nat 11 and reads == 3 and renders == 2;
  assert g.within<Text>("inner",func() = g.cell("input",#nat 99)) == "inner(input)";
  assert g.peek(x) == #pair(5,1)
};
check(null);
var events = 0;
check(?(func(part : A.Part,_ : Text) { if (part == #events) events += 1 }));
assert events > 0;

// Report 015. Each edit replaces six dependencies. The three siblings
// never receive a signal, so lazy cleanup at their next visit cannot help.
func oneLeaf() {
  let g = A.Engine<Nat>(func(a,b) = a == b, func n = debug_show n, null);
  let cells = P.Array_tabulate<Text>(8, func i = g.cell("x" # debug_show i, 0));
  func build(i : Nat) : Text {
    if (i >= 8) return cells[i-8];
    let left = build(2*i);
    let right = build(2*i+1);
    func read(x : Text) : Nat { if (i >= 4) g.get(x) else g.force(x) };
    g.thunk("t" # debug_show i, "sum", func() = read(left) + read(right))
  };
  let root = build(1);
  func check(expected : Nat) {
    assert g.force(root) == expected;
    let stats = g.readerStats();
    assert stats.live == 14;
    assert stats.obsolete == 0
  };
  check(0);
  var i = 1;
  while (i <= 100) {
    g.put(cells[0], i % 2);
    check(i % 2);
    i += 1
  };
  // Exercise a formerly quiet sibling to check that its live reader survived.
  g.put(cells[1], 7);
  check(7)
};
oneLeaf();
P.debugPrint("Engine checks passed")
