"""Two netlists of one module (yosys write_json), equal up to the names of wires?  Every cell and bit gets a colour from what feeds
it, over and over; then both must have the same colours.  Natty's new ports and parameters do not count (NEW)."""
import hashlib, json, re, sys
from collections import Counter
NEW = re.compile(r"(natty_\w+|nt_\w+|NATTY|natty|clk_114|rst_out|aux_accept|aux_valid)$")      # clk_114, rst_out: of the instance minimig only; aux_*: eaga_pixel's outputs for Natty
H = lambda *a: hashlib.md5(repr(a).encode()).hexdigest()
def colours(path):
    mod = next(m for m in json.load(open(path))["modules"].values() if not int(m["attributes"].get("blackbox", "0"), 2))
    cells = []
    for name, c in mod["cells"].items():
        own = not name.startswith("$")
        keep = lambda n: not (NEW.match(n) and (n not in ("clk_114", "rst_out") or name.endswith("minimig")))
        con = {p: b for p, b in c["connections"].items() if keep(p)}
        d = c.get("port_directions", {})
        cells.append((name + " " + c["type"], H(c["type"], name.rsplit(".", 1)[-1] if own else "", sorted((k, v) for k, v in c["parameters"].items() if keep(k))), con, d))
    col = {}
    for n, p in mod["ports"].items():
        for i, b in enumerate(p["bits"]):
            if p["direction"] != "output" and not NEW.match(n): col[b] = H("port", n, i)
    pins = {}                                                             # bits of an instance whose directions yosys does not know
    for nm, h, con, d in cells:
        for p, bits in con.items():
            if d.get(p) != "input":
                for i, b in enumerate(bits): pins.setdefault(b, []).append((h, p, i, con, d))
    base = dict(col)
    for _ in range(40):
        cc = {}
        for nm, h, con, d in cells:
            cc[id(con)] = H(h, [(p, [col.get(b, b if isinstance(b, str) else "nothing drives it") for b in bits]) for p, bits in sorted(con.items()) if d.get(p) == "input"])
        new = dict(base)
        for b, l in pins.items():
            if isinstance(b, int): new[b] = H(base.get(b), sorted((cc[id(con)], p, i) for h, p, i, con, d in l))
        col = new
    seen = lambda b: col.get(b, b if isinstance(b, str) else "nothing drives it")
    key = lambda h, con: H(h, [(p, [seen(b) for b in bits]) for p, bits in sorted(con.items())])
    names = {key(h, con): nm for nm, h, con, d in cells}
    out = Counter(key(h, con) for nm, h, con, d in cells)
    ports = {n: [seen(b) for b in p["bits"]] for n, p in mod["ports"].items() if p["direction"] == "output" and not NEW.match(n)}
    return out, ports, len(cells), names
a, b = colours(sys.argv[1]), colours(sys.argv[2])
diff = sum(((a[0] - b[0]) + (b[0] - a[0])).values()) + sum(a[1].get(k) != b[1].get(k) for k in set(a[1]) | set(b[1]))
for x, y in ((a, b), (b, a)):
    for k in list(x[0] - y[0])[:5]: print("       only in one:", x[3][k])
print(f"       {a[2]} and {b[2]} cells, {diff} that differ")
sys.exit(diff != 0)
