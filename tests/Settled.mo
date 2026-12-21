import A "../src/lib";
import C "Common";
import P "mo:⛔";

module {
  type V = [Nat];
  public func run(plan : [[Text]], capture : Bool) {
    let g = A.Engine<V>(func(a,b) = a == b,func v = debug_show v,?C.emit);
    func join(a : Text,b : Text) : V { C.concat(g.force(a),g.force(b)) };
    func compute(t : [Text]) : V {
      let op = t[2];
      if (op == "first") return [g.get("published")[0]];
      let a = t[3];
      if (op == "leaf") return g.get(a);
      if (op == "wrap") return g.force(a);
      if (op == "end") return [C.parse(a)];
      if (op == "publish") { let xs = g.force(a); g.put("published",xs); return xs };
      let b = t[4];
      if (op == "observe") { let xs = g.force(a); ignore g.force(b); return xs };
      if (op == "join") return join(a,b);
      if (op == "gate") return if (g.get("present") == [1]) join(b,t[5]) else [C.parse(a)];
      if (op == "range") {
        let lo = C.parse(b);
        let hi = C.parse(t[5]);
        let xs = g.force(a);
        var i = 0;
        while (i < xs.size() and xs[i] < lo) i += 1;
        var j = i;
        while (j < xs.size() and xs[j] < hi) j += 1;
        return C.slice(xs,i,P.abs(j-i))
      };
      assert op == "merge";
      let l = g.force(a);
      let r = g.force(b);
      var i = 0;
      var j = 0;
      P.Array_tabulate<Nat>(l.size()+r.size(),func _ {
        if (j == r.size() or (i < l.size() and l[i] <= r[j])) { i += 1; l[i-1] }
        else { j += 1; r[j-1] }
      })
    };
    for (t in plan.values()) {
      let x = t[1];
      switch (t[0]) {
        case "cell" g.put(x,P.Array_tabulate<Nat>(P.abs(t.size()-2),func i = C.parse(t[i+2])));
        case "task" { ignore g.thunk(x,debug_show t,func() = compute(t)) };
        case "demand" {
          let xs = g.force(x);
          if (capture) C.send("K " # C.un(g.checkpoint(x)));
          C.send("OUT " # debug_show xs);
          C.send("COUNTS " # debug_show (g.countsV8()))
        };
        case _ P.trap("bad command")
      }
    }
  }
}
