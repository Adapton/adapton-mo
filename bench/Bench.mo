import A "../src/lib";
import P "mo:⛔";

module {
  type Block = [Int];
  type Edit = (Nat, Block);
  func min(a : Nat, b : Nat) : Nat { if (a < b) a else b };

  // Bottom-up stable merge sort for the baseline and each leaf.
  func sort(xs : Block) : Block {
    let n = xs.size();
    var a = P.Array_init<Int>(n,0);
    var b = P.Array_init<Int>(n,0);
    for (i in xs.keys()) a[i] := xs[i];
    var width = 1;
    while (width < n) {
      var start = 0;
      while (start < n) {
        let mid = min(start+width,n);
        let end = min(mid+width,n);
        var i = start; var j = mid; var k = start;
        while (k < end) {
          if (j == end or (i < mid and a[i] <= a[j])) {
            b[k] := a[i]; i += 1
          } else { b[k] := a[j]; j += 1 };
          k += 1
        };
        start := end
      };
      let tmp = a; a := b; b := tmp;
      width *= 2
    };
    P.Array_tabulate<Int>(n,func i = a[i])
  };
  func merge(a : Block,b : Block,cap : Nat) : Block {
    var i = 0; var j = 0;
    P.Array_tabulate<Int>(min(a.size()+b.size(),cap),func _ {
      if (j == b.size() or (i < a.size() and a[i] <= b[j])) {
        let x = a[i]; i += 1; x
      } else { let x = b[j]; j += 1; x }
    })
  };
  func run(xs : [Block],edits : [Edit],cap : Nat) : [Block] {
    if (cap == 0) {
      let blocks = P.Array_init<Block>(xs.size(),[]);
      for (i in xs.keys()) blocks[i] := xs[i];
      return P.Array_tabulate<Block>(edits.size()+1,func i {
        if (i > 0) {
          let (p,x) = edits[i-1];
          blocks[p] := x
        };
        sort(P.Array_tabulate<Int>(xs.size()*256,func j = blocks[j/256][j%256]))
      })
    };
    let g = A.Engine<Block>(func(a,b) = a == b,func _ = "",null);
    let cells = P.Array_tabulate<Text>(xs.size(),func i = g.cell("x"#A.decimal(i),xs[i]));
    func build(i : Nat,l : Nat,r : Nat) : Text {
      let name = "t"#A.decimal(i);
      if (l+1 == r) return g.thunk(name,cells[l],func() = sort(g.get(cells[l])));
      let mid = (l+r)/2;
      let a = build(2*i,l,mid);
      let b = build(2*i+1,mid,r);
      g.thunk(name,debug_show(a,b,cap),func() = merge(g.force(a),g.force(b),cap))
    };
    let root = build(1,0,xs.size());
    P.Array_tabulate<Block>(edits.size()+1,func i {
      if (i > 0) { let (p,x) = edits[i-1]; g.put(cells[p],x) };
      g.force(root)
    })
  };
  public func trial(n : Nat,seed : Nat,m : Nat,rot : Nat) {
    var state = seed;
    let xs = P.Array_tabulate<Block>(n/256,func _ {
      P.Array_tabulate<Int>(256,func _ {
        state := state*48271%2147483647; state
      })
    });
    let edits = P.Array_tabulate<Edit>(m,func i {
      let p = (11+37*i)%xs.size();
      (p,P.Array_tabulate<Int>(256,func j = if (j == 0) -(i:Int)-1 else xs[p][j]))
    });
    let caps = [0,256,n/10,n];
    let rows = P.Array_init<[Block]>(4,[]);
    for (i in caps.keys()) {
      let j = (rot+i)%4;
      P.debugPrint("start");
      rows[j] := run(xs,edits,caps[j]);
      P.debugPrint("stop")
    };
    for (j in [1,2,3].values()) {
      for (i in rows[0].keys()) {
        assert rows[j][i].size() == caps[j];
        for (k in rows[j][i].keys()) assert rows[j][i][k] == rows[0][i][k]
      }
    }
  }
}
