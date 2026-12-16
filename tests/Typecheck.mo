import A "../src/lib";
import C "Common";
import P "mo:⛔";

module {
  type Binding = (Text,Nat);
  type V = {
    #branch : (Text,Text); #bucket : [Binding]; #ref : Text;
    #nat : Nat; #checked : (Nat,Nat); #unit
  };
  type Expr = { #lit : Nat; #real : Float; #variable : Text; #add : (Expr,Expr) };
  type Step = (Text,Expr,Text);
  func ref(v : V) : Text { let (#ref x) = v else return C.fail<Text>(); x };
  func num(v : V) : Nat { let (#nat x) = v else return C.fail<Nat>(); x };
  func bit(h : Nat64,i : Nat) : Bool = (h >> P.natToNat64(i)) & 1 != 0;

  public func run(n : Nat,k : Nat,edits : [C.Edit]) {
    let g = A.Engine<V>(func(a,b) = a == b,func x = debug_show x,?C.emit);
    var depth = 0;
    while (2 ** depth < n) depth += 1;
    func empty(path : Text,i : Nat) : Text {
      let value : V = if (i == depth) #bucket([]) else {
        let r = empty(path # "1",i+1);
        #branch(empty(path # "0",i+1),r)
      };
      g.cell(A.call("ctx",path),value)
    };
    // New bindings copy one root-to-bucket path, sharing untouched branches.
    func insert(root : Text,x : Text,t : Nat) : Text {
      let h = C.hash(x);
      func go(c : Text,path : Text,i : Nat) : Text {
        let v : V = switch (g.get(c)) {
          case (#bucket bs) #bucket(C.concat<Binding>(bs,[(x,t)]));
          case (#branch(l,r)) {
            if (bit(h,i)) #branch(l,go(r,path # "1",i+1))
            else #branch(go(l,path # "0",i+1),r)
          };
          case _ C.fail<V>()
        };
        g.cell(A.call("ctx-" # x,path),v)
      };
      go(root,"/",0)
    };
    func find(root : Text,x : Text) : Nat {
      let h = C.hash(x);
      var c = root;
      var i = 0;
      while (i < depth) {
        let right = bit(h,i);
        c := ref(g.getAt(c,func(v : V) : V {
          let (#branch(l,r)) = v else return C.fail<V>();
          #ref(if (right) r else l)
        },if (right) "right" else "left"));
        i += 1
      };
      num(g.getAt(c,func(v : V) : V {
        let (#bucket bs) = v else return C.fail<V>();
        for ((s,t) in bs.values()) { if (s == x) return #nat t };
        #nat 3
      },"key " # x))
    };
    func infer(root : Text,e : Expr) : (Nat,Nat) {
      switch e {
        case (#lit _) (0,0);
        case (#real _) (1,0);
        case (#variable x) {
          let t = find(root,x);
          (t,if (t == 3) 1 else 0)
        };
        case (#add(a,b)) {
          func errors((t,n) : (Nat,Nat)) : Nat = n + (if (t == 1 or t == 2) 1 else 0);
          (0,errors(infer(root,a))+errors(infer(root,b)))
        }
      }
    };
    func dest(x : Text) : Text = A.call("defs","def-" # x # "-value");
    func step((x,e,before) : Step) {
      let root = ref(g.get(before));
      let result = g.memo("check-" # x,debug_show(root,e),func() = #checked(infer(root,e)));
      let (#checked(t,errors)) = result else P.trap("invalid check");
      g.put(A.call("errors",x),#nat errors);
      g.put(dest(x),#ref(insert(root,x,t)))
    };
    let init = g.cell("defs(init)",#ref(empty("/",0)));
    let steps = P.Array_init<Step>(2*n,("",#lit 0,""));
    var j = 0;
    while (j < n) {
      let a = "a" # A.decimal(j);
      let prev = if (j == 0) "" else "b" # A.decimal(j-1);
      steps[2*j] := (a,#lit j,if (j == 0) init else dest(prev));
      let rhs : Expr = if (j == 0) #lit 0 else #variable prev;
      steps[2*j+1] := ("b" # A.decimal(j),#add(#variable a,rhs),dest(a));
      j += 1
    };
    func symbol(i : Nat) : Text = "def-" # steps[i].0;
    func make(lo : Nat,hi : Nat) : Text {
      let ss = P.Array_tabulate<Step>(hi-lo,func i = steps[i+lo]);
      g.thunk(A.call("defs",symbol(lo) # "-step"),debug_show ss,func() {
        for (s in ss.values()) step(s);
        #unit
      })
    };
    var chunks : [(Nat,Nat,Text)] = [];
    var lo = 0;
    while (lo < steps.size()) {
      var hi = lo+1;
      while (hi < steps.size() and not C.boundary(symbol(hi),k)) hi += 1;
      chunks := C.concat(chunks,[(lo,hi,make(lo,hi))]);
      lo := hi
    };
    func tree(start : Nat,end : Nat) : ?Text {
      if (start >= end) return null;
      var best = start;
      var i = start+1;
      while (i < end) {
        if (C.level(symbol(chunks[i].0)) > C.level(symbol(chunks[best].0))) best := i;
        i += 1
      };
      let l = tree(start,best);
      let r = tree(best+1,end);
      let (a,_,t) = chunks[best];
      ?g.thunk(A.call("defs",symbol(a) # "-node"),debug_show(l,t,r),func() {
        switch l { case (?x) ignore g.force(x); case null {} };
        ignore g.force(t);
        switch r { case (?x) ignore g.force(x); case null {} };
        #unit
      })
    };
    let root = C.un(tree(0,chunks.size()));
    let last = dest(steps[steps.size()-1].0);
    func observe() {
      ignore g.force(root);
      ignore g.get(last);
      let ctx = ref(g.get(last));
      var row = "";
      for ((x,_,_) in steps.values()) {
        if (row != "") row #= ",";
        row #= A.decimal(100*find(ctx,x)+num(g.get(A.call("errors",x))))
      };
      C.send("OUT [" # row # "]")
    };
    observe();
    for ((i,kind) in edits.values()) {
      let e : Expr = switch kind {
        case "same" #add(#lit i,#lit 1000);
        case "orig" #lit i;
        case "new" #real 1.5;
        case _ C.fail<Expr>()
      };
      let (x,_,before) = steps[2*i];
      steps[2*i] := (x,e,before);
      for ((a,b,_) in chunks.values()) {
        if (a <= 2*i and 2*i < b) ignore make(a,b)
      };
      observe()
    }
  }
}
