import A "../src/lib";
import P "mo:⛔";

module {
  public type Edit = (Nat,Text);
  public type Entry = (Text,Nat);
  public type Chunk = [Entry];
  public type Stream = ?(Text,Chunk,Text);
  public type Tree = { #leaf : (Text,Chunk); #fork : (Text,Text,Text) };
  public type Link = ?(Text,Chunk,Text);
  public type Value = {
    #nat : Nat; #link : Link; #tree : Tree; #root : ?Text;
    #stream : Stream; #grown : (Text,Stream); #built : (Text,Text)
  };
  public type Graph = A.Engine<Value>;
  public func fail<T>() : T { P.trap("unexpected experiment value") };
  public func un<T>(x : ?T) : T { switch x { case (?v) v; case null fail<T>() } };
  public func stream(x : Value) : Stream { switch x {case (#stream s) s; case _ fail<Stream>()} };
  public func tree(x : Value) : Tree { switch x {case (#tree t) t; case _ fail<Tree>()} };
  public func root(x : Value) : ?Text { switch x {case (#root t) t; case _ fail<?Text>()} };
  public func link(x : Value) : Link { switch x {case (#link t) t; case _ fail<Link>()} };
  public func slice<T>(a : [T],start : Nat,n : Nat) : [T] {
    P.Array_tabulate<T>(n,func i = a[start+i])
  };
  public func tail<T>(xs : [T]) : [T] {
    let size = xs.size();
    if (size == 0) return [];
    slice(xs,1,P.abs(size-1))
  };
  public func concat<T>(a : [T],b : [T]) : [T] {
    P.Array_tabulate<T>(a.size()+b.size(),func i = if (i < a.size()) a[i] else b[i-a.size()])
  };
  public func parse(t : Text) : Nat {
    var n = 0;
    for (c in t.chars()) {
      assert c >= '0' and c <= '9';
      n := n*10 + P.nat32ToNat(P.charToNat32(c)) - 48
    };
    n
  };
  // Zero-key SipHash-1-3, little endian.
  public func hash(x : Text) : Nat64 {
    var a : Nat64 = 0x736f6d6570736575;
    var b : Nat64 = 0x646f72616e646f6d;
    var c : Nat64 = 0x6c7967656e657261;
    var d : Nat64 = 0x7465646279746573;
    func mix() {
      a +%= b; b := (b <<> 13) ^ a; a := a <<> 32;
      c +%= d; d := (d <<> 16) ^ c;
      a +%= d; d := (d <<> 21) ^ a;
      c +%= b; b := (b <<> 17) ^ c; c := c <<> 32
    };
    func block(m : Nat64) { d ^= m; mix(); a ^= m };
    let bytes = P.encodeUtf8(x);
    var m : Nat64 = 0;
    var shift : Nat64 = 0;
    for (v in bytes.values()) {
      m |= P.natToNat64(P.nat8ToNat(v)) << shift;
      shift += 8;
      if (shift == 64) { block(m); m := 0; shift := 0 }
    };
    block(m | (P.natToNat64(bytes.size()) << 56));
    c ^= 255; mix(); mix(); mix();
    a ^ b ^ c ^ d
  };
  public func level(s : Text) : Nat {
    var h = hash(s);
    var result = 0;
    var weight = 1;
    var i = 0;
    while (i < 4) {
      var j = 0;
      var v = h & 65535;
      while (j < 16 and v & 1 == 0) { j += 1; v >>= 1 };
      result += weight*j; weight *= 64; i += 1; h >>= 16
    };
    result
  };
  public func boundary(s : Text,k : Nat) : Bool { level(s) >= k*262144 };
  public func raw(n : Nat,seed : Nat) : Chunk {
    var state = seed;
    P.Array_tabulate<Entry>(n,func i {
      state := ((state * 48271) % 4294967296) % 2147483647;
      (A.decimal(i+1),state % (n*137))
    })
  };
  public func build(g : Graph,items : [(Text,Chunk)]) : Text {
    g.within<Text>("inputList",func() {
      var tail : Link = null;
      var i = items.size();
      while (i > 0) {
        i -= 1;
        let (s,vs) = items[i];
        tail := ?(s,vs,g.cell(s,#link tail))
      };
      g.cell("inputHead",#link tail)
    })
  };
  public func nil(g : Graph) : Text { g.thunk("(nilChunks)","empty",func() = #stream null) };
  func outLeaf(g : Graph,s : Text,vs : Chunk) : Text {
    g.cell(s # "-oelement",#tree(#leaf(s,vs)))
  };
  func grow(g : Graph,cur : Stream,l : Text,parent : Nat) : Value {
    switch cur {
      case null #grown(l,null);
      case (?(s,xs,next)) {
        let h = level(s);
        if (h > parent) return #grown(l,cur);
        let leaf = outLeaf(g,s,xs);
        let pair = g.memo(s # "-orec1",debug_show(cur,leaf,h),func() =
          grow(g,stream(g.force(next)),leaf,h));
        let (#grown(r,rest)) = pair else return fail<Value>();
        let f = g.cell(s # "-obinary",#tree(#fork(s,l,r)));
        g.memo(s # "-orec2",debug_show(rest,f,parent),func() = grow(g,rest,f,parent))
      }
    }
  };
  public func output(g : Graph,c : Stream) : Value {
    switch c {
      case null #root null;
      case (?(s,xs,next)) {
        let rest = stream(g.force(next));
        let (#grown(t,_)) = grow(g,rest,outLeaf(g,s,xs),99999999) else return fail<Value>();
        #root (?t)
      }
    }
  };
  public func observe(g : Graph,t : Value,tracked : Bool) {
    var row = "";
    func walk(x : Text) {
      switch (tree(if (tracked) g.get(x) else g.peek(x))) {
        case (#leaf(_,vs)) {
          for ((_,v) in vs.values()) {
            if (row != "") row #= ",";
            row #= A.decimal(v)
          }
        };
        case (#fork(_,l,r)) { walk(l); walk(r) }
      }
    };
    switch (root(t)) { case (?x) walk(x); case null {} };
    send("OUT [" # row # "]")
  };
  // The WASI debug printer truncates at 512 bytes. Prefix continuation
  // fragments with + and keep each fragment below the limit even for UTF-8.
  public func send(line : Text) {
    if (P.encodeUtf8(line).size() <= 500) { P.debugPrint(line); return };
    var chunk = "";
    var i = 0;
    for (c in line.chars()) {
      chunk #= P.charToText(c); i += 1;
      if (i == 120) { P.debugPrint("+" # chunk); chunk := ""; i := 0 }
    };
    P.debugPrint(chunk)
  };
  public func emit(part : A.Part,s : Text) {
    let prefix = switch part {case (#events) "E "; case (#nodes) "N "; case (#edges) "D "};
    send(prefix # s)
  };
  public func graph() : Graph {
    A.Engine<Value>(func(a,b) = a == b, func(v) = debug_show v, ?emit)
  }
}
