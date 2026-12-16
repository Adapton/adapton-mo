import A "../src/lib";
import C "Common";
import P "mo:⛔";

module {
  public class Sorter(g : C.Graph,k : Nat) {
    var elements = 0;
    var chunks = 0;
    var merged = 0;
    public func sortLeaf(s : Text,vs : C.Chunk,nil : Text) : C.Value {
      elements += vs.size(); chunks += 1;
      g.poke("chunkElements",#nat elements); g.poke("chunks",#nat chunks);
      // Stable insertion sort within a single leaf.
      let buf = P.Array_init<C.Entry>(vs.size(),("",0));
      for (i in vs.keys()) {
        var j = i;
        while (j > 0 and buf[j-1].1 > vs[i].1) { buf[j] := buf[j-1]; j -= 1 };
        buf[j] := vs[i]
      };
      #stream (?(s,P.Array_tabulate<C.Entry>(vs.size(),func i = buf[i]),nil))
    };
    func advance(c : C.Stream,i : Nat) : (C.Stream,Nat) {
      let (_,xs,t) = C.un(c);
      if (i+1 < xs.size()) (c,i+1) else (C.stream(g.force(t)),0)
    };
    public func merge(a : C.Stream,i0 : Nat,b : C.Stream,j0 : Nat,nil : Text) : C.Value {
      var x = a; var y = b; var i = i0; var j = j0;
      var acc : C.Chunk = [];
      func bump() { merged += acc.size(); g.poke("chunkMerged",#nat merged) };
      loop {
        if (x == null and y == null) {
          if (acc.size() == 0) return #stream null;
          bump(); return #stream (?(acc[0].0,acc,nil))
        };
        let takeX = y == null or (x != null and C.un(x).1[i].1 <= C.un(y).1[j].1);
        let e = if (takeX) C.un(x).1[i] else C.un(y).1[j];
        if (acc.size() > 0 and C.boundary(e.0,k)) {
          bump();
          let args = (x,i,y,j);
          let next = g.thunk(e.0,debug_show args,func() = merge(args.0,args.1,args.2,args.3,nil));
          return #stream (?(acc[0].0,acc,next))
        };
        acc := C.concat(acc,[e]);
        if (takeX) {
          let (z,p) = advance(x,i); x := z; i := p
        } else {
          let (z,p) = advance(y,j); y := z; j := p
        }
      }
    };
  };

  public func run(n : Nat,k : Nat,seed : Nat,extra : Nat,removals : [Nat]) {
    let g = C.graph();
    let limit = k+extra;
    ignore g.cell("levelTree(stickyLevel)",#nat(limit*262144));
    func sticky(s : Text) : Bool = C.boundary(s,limit);
    func name(s : Text) : Text {
      if (not sticky(s)) return s;
      var i = 1;
      loop {
        let d = A.call(s,A.decimal(i));
        if (not sticky(d)) return d;
        i += 1
      }
    };
    var inputs : [(Text,C.Chunk)] = [];
    var current : C.Chunk = [];
    func flush() {
      if (current.size() > 0) {
        inputs := C.concat(inputs,[(current[0].0,current)]);
        current := []
      }
    };
    for ((s,x) in C.raw(n,seed).values()) {
      if (C.boundary(s,k)) flush();
      if (sticky(s)) inputs := C.concat<(Text,C.Chunk)>(inputs,[(s,[])]);
      current := C.concat(current,[(name(s),x)])
    };
    flush();
    let head = C.build(g,inputs);
    let sorter = Sorter(g,k);
    func balanced(xs : C.Link,len : Nat,nil : Text) : C.Value {
      let (s,vs,next) = C.un(xs);
      if (len <= 1) {
        if (vs.size() == 0) return #stream null;
        return g.memo(A.call("chunkSort",s),debug_show(s,vs,nil),func() = sorter.sortLeaf(s,vs,nil))
      };
      let lo = if (len < 3) 1 else len/3;
      var c = next; var best = 0; var ys : C.Link = null;
      var high = 0; var i = 1;
      while (i+lo <= len) {
        let z = C.link(g.get(c));
        let (u,_,tail) = C.un(z);
        let h = C.level(u);
        if (i >= lo and h >= high) { high := h; best := i; ys := z };
        c := tail; i += 1
      };
      let (right,cut) = (ys,best);
      let split = C.un(right).0;
      let l = g.memo(A.call(split,"CL"),debug_show(xs,cut),func() = balanced(xs,cut,nil));
      let r = g.memo(A.call(split,"CR"),debug_show(right,len,cut),func() = balanced(right,len-cut,nil));
      g.within<C.Value>(A.call("cmerge",split),func() = sorter.merge(C.stream(l),0,C.stream(r),0,nil))
    };
    let sorted = g.within<Text>("mergeSort",func() {
      let nil = C.nil(g);
      g.thunk("balancedChunkResult",debug_show(head,k,nil),func() {
        let xs = C.link(g.get(head));
        var tail = xs; var len = 0;
        while (tail != null) {
          len += 1;
          tail := C.link(g.get(C.un(tail).2))
        };
        if (len == 0) #stream null else balanced(xs,len,nil)
      })
    });
    let result = g.thunk("OutTree",sorted,func() =
      g.within<C.Value>("outputTree",func() = C.output(g,C.stream(g.force(sorted)))));
    func observe() = C.observe(g,g.force(result),true);
    func read(c : Text) : (Text,C.Chunk,Text) = C.un(C.link(g.get(c)));
    func replace(c : Text,vs : C.Chunk) {
      let (s,_,t) = read(c);
      g.put(c,#link (?(s,vs,t)))
    };
    func drop(c : Text) = g.put(c,g.get(read(c).2));
    func remove(target : Text) {
      var c = head;
      var prev = "";
      loop {
        let (s,vs,next) = read(c);
        if (s == target) {
          let rest = C.tail(vs);
          if (prev != "" and not sticky(read(prev).0)) {
            replace(prev,C.concat(read(prev).1,rest)); drop(c)
          } else if (rest.size() == 0) drop(c)
          else g.put(c,#link (?(rest[0].0,rest,next)));
          return
        };
        for (i in vs.keys()) {
          if (vs[i].0 == target) {
            replace(c,P.Array_tabulate<C.Entry>(vs.size()-1,func j = vs[if (j < i) j else j+1]));
            return
          }
        };
        prev := c; c := read(c).2
      }
    };
    observe();
    for (p in removals.values()) { remove(name(A.decimal(p+1))); observe() }
  }
}
