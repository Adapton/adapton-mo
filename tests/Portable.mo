import A "../src/lib";
import C "Common";
import P "mo:⛔";

module {
  type V = { #nat : Nat; #pair : (V,V); #ref : Text };
  func num(v : V) : Nat { let (#nat x) = v else return C.fail<Nat>(); x };
  func pair(v : V) : (V,V) { let (#pair x) = v else return C.fail<(V,V)>(); x };
  func ref(v : V) : Text { let (#ref x) = v else return C.fail<Text>(); x };

  public func run(program : Text) {
    let g = A.Engine<V>(func(a,b) = a == b,func _ = "",?C.emit);
    let tokens = P.Array_init<Text>(program.size()+1,"");
    var n = 0;
    for (c in program.chars()) {
      if (c == ' ' or c == '\n') {
        if (tokens[n] != "") n += 1;
        if (c == '\n') { tokens[n] := "."; n += 1 }
      } else tokens[n] #= P.charToText(c)
    };
    let bodies = P.Array_init<(Nat,Nat)>(n,(0,0));
    func execute(id : Nat) : V {
      let (start,end) = bodies[id];
      let regs = P.Array_init<V>(end - start,#nat 0);
      var i = start;
      func word() : Text { i += 1; tokens[i-1] };
      func read() : V = regs[C.parse(word())];
      let result = C.parse(word());
      var r = 0;
      while (i < end) {
        regs[r] := switch (word()) {
          case "N" (#nat(C.parse(word())));
          case "P" (#pair(read(),read()));
          case "F" pair(read()).0;
          case "S" pair(read()).1;
          case "A" (#nat(num(read()) + num(read())));
          case "C" {
            let same = read() == read();
            let x = read(); let y = read();
            if (same) x else y
          };
          case "G" g.get(ref(read()));
          case "R" (#ref(word()));
          case "W" (#ref(g.cell(word(),read())));
          case "Q" g.force(word());
          case "M" {
            let name = word(); let key = word();
            g.memo(name,key,func() = execute(C.parse(key)))
          };
          case _ C.fail<V>()
        };
        r += 1
      };
      regs[result]
    };
    var i = 0;
    while (i < n) {
      let start = i;
      while (tokens[i] != ".") i += 1;
      switch (tokens[start]) {
        case "B" { bodies[C.parse(tokens[start+1])] := (start+2,i) };
        case "T" {
          let key = tokens[start+2];
          ignore g.thunk(tokens[start+1],key,func() = execute(C.parse(key)))
        };
        case "I" { ignore execute(C.parse(tokens[start+1])) };
        case "D" {
          var row = "OUT [";
          var sep = "";
          var j = start+1;
          while (j < i) {
            var v = execute(C.parse(tokens[j]));
            while (v != #nat 0) {
              let (x,xs) = pair(v);
              row #= sep # A.decimal(num(x));
              sep := ","; v := xs
            };
            j += 1
          };
          C.send(row # "]")
        };
        case _ C.fail<()>()
      };
      i += 1
    }
  }
}
