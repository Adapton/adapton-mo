import Merge "Merge";
import A "../src/lib";
import C "Common";
import P "mo:⛔";

module {
  type Step = (Text,Text,Text,Text,Bool);
  public func run(sorting : Bool,treeMode : Bool,n : Nat,k : Nat,seed : Nat,edits : [C.Edit]) {
    let g = C.graph();
    let sorter = Merge.Sorter(g,k);
    let raw = C.raw(n,seed);
    let head = C.build(g,P.Array_tabulate<(Text,C.Chunk)>(n,func i = (raw[i].0,[raw[i]])));
    let nil = C.nil(g);
    func leaf(s : Text,xs : C.Chunk) : Text = g.cell(s # "-leaf",#tree(#leaf(s,xs)));
    func chunk(s : Text,vs : C.Chunk,t : Text) : (Text,Text) {
      var xs = vs;
      var c = t;
      loop {
        let stop = func() : (Text,Text) = (leaf(s,xs),c);
        switch (C.link(g.get(c))) {
          case null return stop();
          case (?(x,ys,next)) {
            if (C.boundary(x,k)) return stop();
            xs := C.concat(xs,ys); c := next
          }
        }
      }
    };
    func grow(c : Text,l : Text,parent : Nat,end : Text) : C.Value {
      switch (C.link(g.get(c))) {
        case null #built(l,end);
        case (?(s,xs,t)) {
          let h = C.level(s);
          if (h > parent) return #built(l,c);
          let (a,rest) = chunk(s,xs,t);
          let (#built(r,next)) = g.memo(s # "-rec1",debug_show(rest,a,h,end),
            func() = grow(rest,a,h,end)) else return C.fail<C.Value>();
          let f = g.cell(s # "-binary",#tree(#fork(s,l,r)));
          g.memo(s # "-rec2",debug_show(next,f,parent,end),func() = grow(next,f,parent,end))
        }
      }
    };
    func input() : C.Value {
      let (?(s,xs,t)) = C.link(g.get(head)) else return #root null;
      let end = g.cell("(nilList)",#link null);
      let (l,c) = chunk(s,xs,t);
      let (#built(r,_)) = grow(c,l,99999999,end) else return C.fail<C.Value>();
      #root (?r)
    };
    let tree = g.thunk("InTree",debug_show(k,head),func() = g.within<C.Value>("inputTree",input));
    let root = g.timed<Text>("inputTree",func() {
      let value = g.force(tree);
      if (treeMode) g.cell("treeRoot",value) else ""
    });
    func append(a : C.Stream,b : C.Stream) : C.Value {
      let (?(s,xs,t)) = a else return #stream b;
      let next = g.thunk(s,debug_show(a,b),func() = append(C.stream(g.force(t)),b));
      #stream (?(s,xs,next))
    };
    func reduce(x : Text) : C.Stream {
      let node = C.tree(g.get(x));
      switch node {
        case (#leaf(s,xs)) {
          if (not sorting) return ?(s,xs,nil);
          C.stream(g.memo(A.call("chunkSort",s),debug_show(s,xs,nil),
            func() = sorter.sortLeaf(s,xs,nil)))
        };
        case (#fork(s,l,r)) C.stream(g.memo(s,debug_show node,func() {
          let a = reduce(l);
          let b = reduce(r);
          if (sorting) g.within<C.Value>(A.call("cmerge",s),func() = sorter.merge(a,0,b,0,nil))
          else g.within<C.Value>(A.call("append",s),func() = append(a,b))
        }))
      }
    };
    func output() : C.Value {
      let current = if (treeMode) g.get(root) else g.force(tree);
      switch (C.root(current)) {
        case null #root null;
        case (?x) C.output(g,reduce(x))
      }
    };
    let out = g.thunk("OutTree",debug_show(tree,root),func() = g.within<C.Value>("outputTree",output));
    func observe(span : Text) {
      let t = g.timed<C.Value>(span,func() = g.force(out));
      C.observe(g,t,false)
    };
    observe("outputTree");

    func get(x : Text) : C.Tree = C.tree(g.get(x));
    func first(x : Text) : C.Chunk {
      switch (get(x)) {case (#leaf(_,vs)) vs; case (#fork(_,l,_)) first(l)}
    };
    func join(l : Text,r : Text,tail : C.Chunk) : Text {
      let a = get(l);
      let b = get(r);
      switch (a,b) {
        case (#leaf(s,vs),#leaf _) {
          g.put(l,#tree(#leaf(s,C.concat(vs,tail)))); return l
        };
        case (#fork(s,ll,lr),_) {
          let higher = switch b {case (#leaf _) true; case (#fork(y,_,_)) C.level(s) >= C.level(y)};
          if (higher) {
            g.put(l,#tree(#fork(s,ll,join(lr,r,tail)))); return l
          }
        };
        case _ {}
      };
      let (#fork(s,rl,rr)) = b else return C.fail<Text>();
      g.put(r,#tree(#fork(s,join(l,rl,tail),rr))); r
    };
    func replace(path : A.List<Step>,sub : Text) {
      switch path {
        case null g.put(root,#root (?sub));
        case (?((t,s,l,r,left),_)) {
          g.put(t,#tree(if (left) #fork(s,sub,r) else #fork(s,l,sub)))
        }
      }
    };
    func editTree(p : Nat,target : Text,v : Text) {
      let removing = v == "remove";
      var t = C.un(C.root(g.get(root)));
      var path : A.List<Step> = null;
      loop {
        switch (get(t)) {
          case (#fork(s,l,r)) {
            if (removing and target == s) {
              let xs = first(r);
              replace(path,join(l,r,C.tail(xs))); return
            };
            let left = p+1 < C.parse(s);
            path := ?((t,s,l,r,left),path);
            t := if (left) l else r
          };
          case (#leaf(s,xs)) {
            if (not removing) {
              let ys = P.Array_tabulate<C.Entry>(xs.size(),func i =
                if (xs[i].0 == target) (target,C.parse(v)) else xs[i]);
              g.put(t,#tree(#leaf(s,ys)))
            } else if (s != target) {
              var ys : C.Chunk = [];
              for (e in xs.values()) { if (e.0 != target) ys := C.concat(ys,[e]) };
              g.put(t,#tree(#leaf(s,ys)))
            } else if (xs.size() > 1) {
              replace(path,g.within<Text>("inputTree",func() = leaf(xs[1].0,C.tail(xs))))
            } else {
              switch path {
                case null g.put(root,#root null);
                case (?((_,_,_,r,_),up)) replace(up,r)
              }
            };
            return
          }
        }
      }
    };
    // Index zero denotes the head. The remaining indices are the original
    // one-based element names, even after earlier removals.
    let prev = P.Array_init<Nat>(n+1,0);
    let next = P.Array_init<Nat>(n+1,0);
    for (i in raw.keys()) { prev[i+1] := i; next[i+1] := i+2 };
    func cursor(i : Nat) : Text = if (i == 0) head else A.call("inputList",A.decimal(i));
    for ((p,v) in edits.values()) {
      let i = p+1;
      let s = A.decimal(i);
      g.timed<()>("edit",func() {
        if (treeMode) editTree(p,s,v)
        else if (v == "remove") g.put(cursor(prev[i]),g.get(cursor(i)))
        else g.put(cursor(prev[i]),#link (?(s,[(s,C.parse(v))],cursor(i))))
      });
      observe("repair");
      if (v == "remove") {
        next[prev[i]] := next[i];
        if (next[i] <= n) prev[next[i]] := prev[i]
      }
    }
  }
}
