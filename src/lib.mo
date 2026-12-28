import P "mo:⛔";

module {
  public type List<T> = ?(T, List<T>);
  public func reverse<T>(xs : List<T>) : List<T> {
    var result : List<T> = null;
    var tail = xs;
    while (true) {
      switch tail {
        case null return result;
        case (?(x, rest)) { result := ?(x, result); tail := rest };
      }
    };
    result
  };
  public func decimal(n : Nat) : Text {
    if (n < 1000) return debug_show n;
    decimal(n / 10) # debug_show (n % 10)
  };
  public func call(a : Text, b : Text) : Text {
    if (a == "") b else a # "(" # b # ")"
  };
  public func quote(t : Text) : Text {
    var s = "\"";
    for (c in t.chars()) {
      s #= switch c {
        case '\"' "\\\""; case '\\' "\\\\"; case '\n' "\\n"; case '\r' "\\r"; case '\t' "\\t";
        case _ {
          let i = P.nat32ToNat(P.charToNat32(c));
          if (i < 32) {
            let hex = func(d : Nat) : Text {
              P.charToText(P.nat32ToChar(P.natToNat32(if (d < 10) 48+d else 87+d)))
            };
            "\\u00" # hex(i/16) # hex(i%16)
          } else P.charToText(c)
        }
      }
    };
    s # "\""
  };
  type Id = (Text,Nat);
  func spaceName(x : Text) : Text { if (x == "") "Here" else x };
  func nid((x,v) : Id) : Text { "[" # quote(spaceName(x)) # ",\"Now\"," # decimal(v) # "]" };
  type Key<V> = { #cell : V; #thunk : Text };
  type Action<V> = {
    #put : Key<V>;
    #get : (V, V -> V, Text);
    #force : ?V
  };
  type Edge<V> = {
    id : Nat; src : Id; dst : Id;
    var action : Action<V>; var dirty : Bool; var live : Bool;
    var start : Nat; var end : Nat
  };
  type Frame<V> = { id : Id; var trace : List<Edge<V>> };
  type Node<V> = {
    key : Key<V>; space : Text; body : ?(() -> V);
    var version : Nat; var result : ?(Nat,V); var trace : List<Edge<V>>
  };
  type Slot<V> = { name : Text; var node : ?Node<V>; var readers : List<Edge<V>> };
  public type Part = { #events; #nodes; #edges };
  public type Sink = (Part, Text) -> ();

  // An optional sink receives immutable JSON records as they occur.
  // Omit the sink to retain only the graph and the operational counters.
  public type Observer<V> = { value : () -> ?V; release : () -> () };
  public type StandingGroup<V> = { observe : Text -> Observer<V>; stabilize : () -> () };

  public class Engine<V>(equal : (V,V) -> Bool, show : V -> Text, sink : ?Sink) {
    let buckets = P.Array_init<List<Slot<V>>>(4093,null);
    var clock = 0;
    var serial = 1000;
    var scope = "";
    var stack : List<Frame<V>> = null;
    let counters = P.Array_init<Nat>(10,0);
    let logging = switch sink { case null false; case _ true };
    // A baseline belongs to a demand root. Keep immutable values and IDs,
    // never a mutable node whose result may be replaced by the next edit.
    type Sample<V> = { name : Text; version : Nat; value : ?V };
    type Snapshot<V> = { var end : Nat; var rows : [var List<Sample<V>>] };
    var baselines : List<(Text,Snapshot<V>)> = null;
    var pending : ?Text = null;
    var eventCount = 0;
    var counting = true;
    func bump(i : Nat) { if (counting) counters[i] += 1 };
    public func countsV8() : [Nat] { P.Array_tabulate<Nat>(10,func i = counters[i]) };
    public func resetCounts() { for (i in counters.keys()) counters[i] := 0 };
    public func setCounting(enabled : Bool) {
      if (logging and not enabled) P.trap("history requires counters");
      counting := enabled
    };
    func baseline(root : Text) : Snapshot<V> {
      var rest = baselines;
      label scan loop {
        switch rest {
          case null break scan;
          case (?((name,s),tail)) { if (name == root) return s; rest := tail }
        }
      };
      let s : Snapshot<V> = { var end = 0; var rows = P.Array_init<List<Sample<V>>>(buckets.size(),null) };
      baselines := ?((root,s),baselines);
      s
    };
    func find(xs : List<Sample<V>>, x : Text) : ?Sample<V> {
      var rest = xs;
      loop {
        switch rest {
          case null return null;
          case (?(s,tail)) { if (s.name == x) return ?s; rest := tail }
        }
      }
    };
    // Return a JSON record for the caller's optional checkpoints stream.
    public func checkpoint(root : Text) : ?Text {
      if (not logging) return null;
      switch stack { case null {}; case _ P.trap("active demand") };
      if (pending != ?root) P.trap("expected the last completed outer demand");
      pending := null;
      let prior = baseline(root);
      let previous = if (prior.end == 0) "null" else decimal(prior.end);
      let next = P.Array_init<List<Sample<V>>>(buckets.size(),null);
      var rows = "";
      for (i in buckets.keys()) {
        var slots = buckets[i];
        label scan loop {
          let (s,tail) = switch slots { case null break scan; case (?pair) pair };
          slots := tail;
          let n = switch (s.node) { case null continue scan; case (?v) v };
          let x = s.name;
          let (kind,value) = switch (n.key) {
            case (#cell v) ("cell",?v);
            case (#thunk _) ("result",switch (n.result) {case null null; case (?(_,v)) ?v})
          };
          let old = find(prior.rows[i],x);
          let before = switch old {case null "null"; case (?v) nid(x,v.version)};
          let relation = switch (value,old) {
            case (null,_) "unevaluated";
            case (_,null) "new";
            case (?v,?o) switch (o.value) {
              case null "unknown";
              case (?u) if (equal(u,v)) "same" else "changed"
            }
          };
          next[i] := ?({name=x;version=n.version;value},next[i]);
          if (rows != "") rows #= ",";
          rows #= "{\"before\":" # before # ",\"after\":" # nid(x,n.version) #
            ",\"kind\":" # quote(kind) # ",\"relation\":" # quote(relation) # "}"
        }
      };
      prior.rows := next; prior.end := eventCount;
      ?("{\"eventCount\":" # decimal(eventCount) # ",\"previousEventCount\":" # previous #
        ",\"root\":" # nid(root,lookup(root).version) # ",\"comparisons\":[" # rows # "]}")
    };
    // Scan on demand only. Include inactive records still reachable from a slot.
    public func readerStats() : { live : Nat; obsolete : Nat } {
      var live = 0;
      var obsolete = 0;
      for (bucket in buckets.values()) {
        var slots = bucket;
        label scan loop {
          switch slots {
            case null break scan;
            case (?(s,rest)) {
              slots := rest;
              var es = s.readers;
              label readers loop {
                switch es {
                  case null break readers;
                  case (?(e,tail)) {
                    if (e.live) live += 1 else obsolete += 1;
                    es := tail
                  }
                }
              }
            }
          }
        }
      };
      { live; obsolete }
    };
    func slot(x : Text) : Slot<V> {
      let i = P.nat32ToNat(P.hashBlob(P.encodeUtf8(x))) % buckets.size();
      var rest = buckets[i];
      label scan loop {
        switch rest {
          case null break scan;
          case (?(s,more)) { if (s.name == x) return s; rest := more }
        }
      };
      let s : Slot<V> = { name=x; var node=null; var readers=null };
      buckets[i] := ?(s,buckets[i]); s
    };
    func lookup(x : Text) : Node<V> {
      switch (slot(x).node) { case (?n) n; case null P.trap("unknown name: " # x) }
    };
    func tick() : Nat { if (logging) pending := null; clock += 1; clock };
    func tracking() : Bool { logging or (switch stack {case null false; case _ true}) };
    func same(a : Key<V>, b : Key<V>) : Bool {
      switch (a,b) {
        case (#cell x,#cell y) equal(x,y);
        case (#thunk x,#thunk y) x == y;
        case _ false
      }
    };
    func display(k : Key<V>) : Text {
      switch k { case (#cell v) show(v); case (#thunk t) t }
    };
    func record(part : Part, fields : Text) {
      switch sink {
        case (?emit) emit(part,"{\"metaTime\":" # decimal(clock) # "," # fields # "}");
        case null {}
      }
    };
    func event(k : Text, fields : Text) {
      if (logging) { eventCount += 1; pending := null };
      if (logging) record(#events,"\"type\":\"" # k # "\"," # fields)
    };
    func edgeEvent(k : Text,e : Edge<V>) {
      if (logging) event(k,"\"edgeId\":" # decimal(e.id))
    };
    func nodeEvent(k : Text,id : Id) {
      if (logging) event(k,"\"nodeId\":" # nid(id))
    };
    func logNode(x : Text,n : Node<V>) {
      if (not logging) return;
      let fields = switch (n.key) {
        case (#cell v) "\"type\":\"nonThunk\",\"value\":" # quote(show(v));
        case (#thunk k) {
          var trace = "";
          var es = n.trace;
          label scan loop {
            switch es {
              case null break scan;
              case (?(e,rest)) {
                if (trace != "") trace #= ",";
                trace #= decimal(e.id); es := rest
              }
            }
          };
          let r = switch (n.result) {
            case null "null";
            case (?(m,v)) "[" # decimal(m) # "," # quote(show(v)) # "]"
          };
          "\"type\":\"thunk\",\"body\":" # quote(k) # ",\"space\":" # quote(spaceName(n.space)) #
          ",\"trace\":[" # trace # "],\"result\":" # r
        }
      };
      record(#nodes,"\"nodeId\":" # nid(x,n.version) # ",\"node\":{" # fields # "}")
    };
    func logEdge(e : Edge<V>) {
      if (not logging) return;
      let act = switch (e.action) {
        case (#put k) "\"put\",\"value\":" # quote(display(k));
        case (#get(v,_,p)) "\"get\",\"value\":" # quote(show(v)) #
          (if (p == "") "" else ",\"projection\":" # quote(p));
        case (#force null) "\"forceBegin\",\"thunk\":" # quote(e.dst.0);
        case (#force (?v)) "\"force\",\"thunk\":" # quote(e.dst.0) # ",\"value\":" # quote(show(v))
      };
      let times = if (e.start == e.end) decimal(e.start) else "[" # decimal(e.start) # "," # decimal(e.end) # "]";
      record(#edges,"\"edgeId\":" # decimal(e.id) # ",\"edge\":{\"source\":" # nid(e.src) #
        ",\"target\":" # nid(e.dst) # ",\"action\":{\"type\":" # act # "},\"metaTimes\":" # times #
        ",\"status\":\"" # (if (e.dirty) "signaled" else "aligned") # "\"}")
    };
    public func counts() : [Nat] { P.Array_tabulate<Nat>(6,func i = counters[i]) };
    public func timed<T>(name : Text, run : () -> T) : T {
      let before = counts();
      event("timeBegin","\"span\":" # quote(name));
      let v = run();
      var s = "";
      for (i in before.keys()) {
        if (i > 0) s #= ",";
        s #= decimal(counters[i] - before[i])
      };
      event("timeEnd","\"span\":" # quote(name) # ",\"counts\":[" # s # "]");
      v
    };
    public func within<T>(name : Text, run : () -> T) : T {
      let prev = scope;
      scope := call(scope,name);
      let v = run();
      scope := prev; v
    };
    func link(dst : Id, act : Action<V>) : Edge<V> {
      serial += 1;
      let src : Id = switch stack { case null ("",0); case (?(f,_)) f.id };
      let e : Edge<V> = { id=serial; src; dst; var action=act; var dirty=false; var live=true;
                          var start=clock; var end=clock };
      if (tracking()) {
        switch stack { case (?(f,_)) f.trace := ?(e,f.trace); case null {} };
        let s = slot(dst.0);
        s.readers := ?(e,s.readers);
        logEdge(e)
      };
      e
    };
    func mark(e : Edge<V>,b : Bool) {
      if (e.src.1 != 0) bump(if (b) 6 else 7);
      e.dirty := b;
      edgeEvent(if (b) "edgeSignaled" else "edgeAligned",e);
      logEdge(e)
    };
    func observed(e : Edge<V>) : Bool {
      e.live and (switch (e.action) {case (#put _) e.src.1 != 0; case _ true})
    };
    func holds(e : Edge<V>,n : Node<V>) : Bool {
      switch (e.action,n.key) {
        case (#put k,_) same(k,n.key);
        case (#get(v,p,_),#cell w) equal(v,p(w));
        case _ false
      }
    };
    // Readers are stored newest first. Visit live edges in allocation order,
    // then follow the signaled sources in reverse order.
    func signal(x : Text,n : Node<V>) {
      var work : List<Text> = null;
      var started = false;
      func visit(name : Text,direct : Bool) {
        let s = slot(name);
        var xs = s.readers;
        var live : List<Edge<V>> = null;
        label collect loop {
          switch xs {
            case null break collect;
            case (?(e,rest)) { if (e.live) live := ?(e,live); xs := rest }
          }
        };
        s.readers := reverse(live);
        label scan loop {
          switch live {
            case null break scan;
            case (?(e,rest)) {
              live := rest;
              if (observed(e)) {
                if (not started) { nodeEvent("signalingBegin",(x,n.version)); started := true };
                let follow = switch (e.action) {case (#force _) true; case _ direct and not holds(e,n)};
                if (follow and not e.dirty) {
                  mark(e,true);
                  if (e.src.1 != 0) work := ?(e.src.0,work)
                }
              }
            }
          }
        }
      };
      visit(x,true);
      label drain loop {
        switch work { case null break drain; case (?(name,rest)) { work := rest; visit(name,false) } }
      };
      if (started) nodeEvent("signalingEnd",(x,n.version))
    };
    func unlink(xs : List<Edge<V>>) {
      var es = xs;
      loop {
        switch es {
          case null return;
          case (?(e,rest)) {
            e.live := false;
            if (not logging) {
              let target = slot(e.dst.0);
              var prefix : List<Edge<V>> = null;
              var tail = target.readers;
              label find loop {
                switch tail {
                  case null break find;
                  case (?(r,more)) {
                    tail := more;
                    if (r.id == e.id) break find;
                    prefix := ?(r,prefix)
                  }
                }
              };
              label restore loop {
                switch prefix {
                  case null break restore;
                  case (?(r,more)) { tail := ?(r,tail); prefix := more }
                }
              };
              target.readers := tail
            };
            edgeEvent("removeEdge",e); es := rest
          }
        }
      }
    };
    // Only active writers constrain reallocation. Completed writers
    // participate in the ordinary dirtying and repair protocol.
    func checkWrite(s : Slot<V>, k : Key<V>) {
      var fs = stack;
      loop {
        switch fs {
          case null return;
          case (?(f,tail)) {
            if (f.id.0 == s.name) P.trap("cannot replace active thunk");
            var es = s.readers;
            label scan loop {
              switch es {
                case null break scan;
                case (?(e,rest)) {
                  if (e.live and e.src == f.id) {
                    switch (e.action) {
                      case (#put seen) {
                        if (not same(seen,k)) P.trap("conflicting active writes")
                      };
                      case _ {}
                    }
                  };
                  es := rest
                }
              }
            };
            fs := tail
          }
        }
      }
    };
    func allocate(x : Text,k : Key<V>,body : ?(() -> V),poke : Bool) {
      let m = tick();
      let s = slot(x);
      let old = s.node;
      let changed = switch old { case null true; case (?n) not same(k,n.key) };
      if (changed) {
        switch old { case (?n) {
          switch (n.key,k) {
            case (#cell _,#thunk _) P.trap("conflicting node kinds");
            case (#thunk _,#cell _) P.trap("conflicting node kinds");
            case _ {}
          };
          checkWrite(s,k);
          if (not logging) unlink(n.trace)
        }; case null {} };
        let n : Node<V> = { key=k; body; space=scope; var version=m; var result=null; var trace=null };
        s.node := ?n;
        logNode(x,n);
        nodeEvent(if (poke) "pokeNode" else "addNode",(x,m))
      };
      if (not poke) {
        bump(0);
        if (tracking()) edgeEvent("addEdge",link((x,lookup(x).version),#put k))
      };
      switch old { case (?_) { if (changed) signal(x,lookup(x)) }; case null {} }
    };
    public func put(x : Text,v : V) { allocate(x,#cell v,null,false) };
    public func poke(x : Text,v : V) { allocate(x,#cell v,null,true) };
    public func cell(name : Text,v : V) : Text {
      let x = call(scope,name); put(x,v); x
    };
    public func peek(x : Text) : V {
      switch (lookup(x).key) { case (#cell v) v; case _ P.trap("expected cell " # x) }
    };
    public func getAt(x : Text,p : V -> V,description : Text) : V {
      let t = tick();
      let v = p(peek(x));
      if (tracking()) edgeEvent("addEdge",link((x,t),#get(v,p,description)));
      bump(1);
      v
    };
    public func get(x : Text) : V { getAt(x,func(v : V) : V {v},"") };
    public func thunk(name : Text,key : Text,body : () -> V) : Text {
      let x = call(scope,name); allocate(x,#thunk key,?body,false); x
    };
    public func memo(name : Text,key : Text,body : () -> V) : V { force(thunk(name,key,body)) };
    // Editor registrations are independent of the engine's node and edge IDs.
    public func standingGroup() : StandingGroup<V> {
      var live : List<(Nat, Text)> = null;
      var serialNumber = 0;
      func editor() {
        switch stack { case null {}; case _ P.trap("expected an editor operation") }
      };
      object {
        public func observe(root : Text) : Observer<V> {
          editor();
          ignore force(root);
          serialNumber += 1;
          let id = serialNumber;
          live := ?((id, root), live);
          var active = true;
          object {
            public func value() : ?V {
              editor();
              if (active) ?force(root) else null
            };
            public func release() {
              editor();
              if (active) {
                active := false;
                var kept : List<(Nat, Text)> = null;
                var rest = live;
                label scan loop {
                  switch rest {
                    case null break scan;
                    case (?(entry, tail)) {
                      if (entry.0 != id) kept := ?(entry, kept);
                      rest := tail
                    }
                  }
                };
                live := reverse(kept)
              }
            }
          }
        };
        public func stabilize() {
          editor();
          var rest = reverse(live);
          label deliver loop {
            switch rest {
              case null break deliver;
              case (?(entry, tail)) {
                ignore force(entry.1);
                rest := tail
              }
            }
          }
        }
      }
    };

    public func force(x : Text) : V {
      let v = demand(x,null);
      bump(2);
      if (logging) { switch stack {case null pending := ?x; case _ {}} };
      v
    };
    func dirty(xs : List<Edge<V>>) : Bool {
      var es = xs;
      loop {
        switch es {
          case null return false;
          case (?(e,rest)) { if (e.dirty) return true; es := rest }
        }
      }
    };
    func repair(xs : List<Edge<V>>) : Bool {
      var es = xs;
      loop {
        switch es {
          case null { if (not dirty(xs)) return true; es := xs };
          case (?(e,rest)) {
            es := rest;
            if (not e.live) return false;
            if (e.dirty) {
              bump(9);
              let x = e.dst.0;
              let ok = switch (e.action) {
                case (#force (?seen)) equal(seen,demand(x,?e)) and not dirty(lookup(x).trace);
                case _ holds(e,lookup(x))
              };
              if (not ok) return false;
              mark(e,false)
            }
          }
        }
      }
    };
    func demand(x : Text, reuse : ?Edge<V>) : V {
      let n = lookup(x);
      let t = tick();
      let id = (x,n.version);
      let cached = n.result;
      let e = switch reuse {
        case (?edge) edge;
        case null {
          switch cached {
            case null { let edge = link((x,t),#force null); edgeEvent("addEdge",edge); edge };
            case (?(_,v)) link((x,t),#force (?v))
          }
        }
      };
      if (logging) event("forceBegin","\"edgeId\":" # decimal(e.id) #
        (switch cached { case null ",\"cacheMiss\":true"; case (?(m,_)) ",\"cacheHit\":" # decimal(m) }));
      switch cached {
        case null { bump(3) };
        case (?(_,v)) {
          let stale = dirty(n.trace);
          if (stale) nodeEvent("repairBegin",id);
          if (not stale or repair(n.trace)) {
            if (stale) bump(8);
            if (stale) event("repairEnd","\"nodeId\":" # nid(id) # ",\"outcome\":\"aligned\"");
            edgeEvent("forceEnd",e); bump(5); return v
          };
          unlink(n.trace);
          n.trace := null; n.result := null; n.version := tick();
          logNode(x,n); nodeEvent("addNode",(x,n.version));
          event("repairEnd","\"nodeId\":" # nid(id) # ",\"outcome\":\"reevaluated\"");
          bump(4)
        }
      };
      let start = clock;
      let saved = stack;
      var current = stack;
      label check loop {
        switch current {
          case null break check;
          case (?(parent,rest)) {
            if (parent.id.0 == x) P.trap("cyclic demand " # x);
            current := rest
          }
        }
      };
      let f : Frame<V> = { id=(x,n.version); var trace=null };
      stack := ?(f,saved);
      let outer = scope; scope := n.space;
      let result = switch (n.body) { case (?run) run(); case null P.trap("expected thunk " # x) };
      let end = tick();
      stack := saved; scope := outer;
      n.result := ?(end,result); n.trace := reverse(f.trace);
      logNode(x,n); edgeEvent("forceEnd",e);
      e.action := #force (?result); e.start := start; e.end := end; e.dirty := false;
      if (dirty(n.trace)) mark(e,true);
      edgeEvent("updateEdge",e); logEdge(e);
      result
    }
  }
}
