// Expected trap. Check the diagnostic so a compilation error cannot pass.
import A "../src/lib";
let g = A.Engine<Nat>(func(a,b) = a == b, A.decimal, null);
let t = g.thunk("t", "body", func() {
  ignore g.cell("x", 1);
  ignore g.cell("x", 2);
  g.get("x")
});
ignore g.force(t);
