import A "../src/lib";

let g = A.Engine<Nat>(func(a,b) = a == b, A.decimal, null);
let x = g.cell("x", 20);
let twice = g.thunk("double", x, func() = 2 * g.get(x));
assert g.force(twice) == 40;
g.put(x, 21);
assert g.force(twice) == 42;

let group = g.standingGroup();
let one = group.observe(twice);
let two = group.observe(twice);
g.put(x, 22);
one.release();
group.stabilize();
assert one.value() == null;
assert two.value() == ?44;
two.release();
assert g.force(twice) == 44;
