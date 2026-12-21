import A "../src/lib";
import P "mo:⛔";

func probe(logging : Bool,count : Bool) {
  var events = 0;
  let sink : A.Sink = func(_,_) { events += 1 };
  let g = A.Engine<Nat>(func(a,b) = a == b,A.decimal,if (logging) ?sink else null);
  g.setCounting(count);
  let x = g.cell("x",0);
  let parity = g.thunk("parity","p",func() = g.get(x) % 2);
  let outer = g.thunk("outer","o",func() = g.force(parity));
  func snapshot() {
    P.debugPrint(debug_show (g.countsV8()));
    g.resetCounts()
  };
  assert g.force(outer) == 0; snapshot();
  g.put(x,2); snapshot();
  assert g.force(outer) == 0; snapshot();
  assert g.force(outer) == 0; snapshot();
  g.put(x,3); assert g.force(outer) == 1; snapshot();
  g.put(x,4); g.put(x,3); assert g.force(outer) == 1; snapshot();
  assert (events > 0) == logging;
  if (not logging) assert g.checkpoint(outer) == null
};
probe(false,true);
probe(true,true);
probe(false,false)
