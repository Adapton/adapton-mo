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
P.debugPrint("Engine checks passed")
