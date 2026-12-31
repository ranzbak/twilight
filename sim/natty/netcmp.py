"""Two netlists of one module (yosys write_json), equal up to the names of wires?  Every cell and bit gets a colour from what feeds
it, over and over; then both must have the same colours.  Those of Natty's pins and switches that are not in the first netlist are taken
out of the second, but only after this: switches and inputs are 0, and an output's net goes nowhere else, or to a pin of that kind (NEW_*)."""
import hashlib, json, re, sys
from collections import Counter
NEW_IN = re.compile(r"(natty_new|natty_req|natty_end|nt_busy|nt_q|nt_irq|irq_v20|ipl_v20|wr_push|NATTY|natty|EAGA|pal_tgl|pal|pl_we|pl)$")      # pins and switches of minimig and TG68K, the fence's of sdram_ctrl and ddr3_fastram; from EAGA on S09's (sim/eaga/cop_same.sh)
NEW_OUT = re.compile(r"(natty_set|natty_clr|natty_inten|nt_we|nt_a|rst_out|aux_accept|aux_valid|wr_took|wr_sent|far_we|far_a|eaga_pal_tgl|eaga_pal|eaga_hn_tgl|eaga_hn_hit|eaga_nt_hit|eaga_nt_a|eaga_pt_hit)$")   # .., eaga_pixel's, and the fence of sdram_ctrl and ddr3_fastram; rst_out, aux_* and S09's (from far_we on) stood open before
top = lambda path: next(m for m in json.load(open(path))["modules"].values() if not int(m["attributes"].get("blackbox", "0"), 2))
first = top(sys.argv[1])
known = set(first["ports"]).union(*(set(c["parameters"]) | set(c["connections"]) for n, c in first["cells"].items() if not n.startswith("$")))
new_in = lambda n: n not in known and NEW_IN.match(n)
new_out = lambda n: n not in known and NEW_OUT.match(n)
NEW = lambda n: new_in(n) or new_out(n)
def wrong(mod):
    """what is not as it must be with Natty off"""
    bad, uses = [], Counter()
    for c in mod["cells"].values():
        for p, b in c["connections"].items(): uses.update(b if not new_out(p) else ())
    for p in mod["ports"].values(): uses.update(p["bits"])
    for name, c in mod["cells"].items():
        if name.startswith("$"): continue
        bad += [f"{name}: {k} = {v}" for k, v in c["parameters"].items() if new_in(k) and int(str(v), 2)]
        for p, bits in c["connections"].items():
            if new_in(p) and set(bits) != {"0"}: bad.append(f"{name}.{p} is not 0")
            if new_out(p) and any(uses[b] for b in bits): bad.append(f"{name}.{p} goes somewhere")
    for n, p in mod["ports"].items():         # the module's own: its new outputs are 0 (its new inputs drive nothing: a cell that used one would differ)
        if new_out(n) and p["direction"] == "output" and n != "rst_out" and set(p["bits"]) != {"0"}: bad.append(f"output {n} is not 0")
    return bad
H = lambda *a: hashlib.md5(repr(a).encode()).hexdigest()
def colours(path):
    mod = top(path)
    cells = []
    uses = Counter(b for c in mod["cells"].values() for l in c["connections"].values() for b in l)
    for name, c in mod["cells"].items():
        own = not name.startswith("$")
        keep = lambda n: not NEW(n)
        con = {p: b for p, b in c["connections"].items() if keep(p)}
        if con.get("audAddr", [])[23:] == ["0"]: con["audAddr"] = con["audAddr"][:23]       # sdram_ctrl's, 24 bits since the 8 MB of Chip RAM
        if all(uses[b] == 1 for b in con.get("snd_ok", [0])): con.pop("snd_ok", None)       # TG68K's: open, or a wire that nobody reads
        d = c.get("port_directions", {})
        cells.append((name + " " + c["type"], H(c["type"], name.rsplit(".", 1)[-1] if own else "", sorted((k, v) for k, v in c["parameters"].items() if keep(k))), con, d))
    col = {}
    for n, p in mod["ports"].items():
        for i, b in enumerate(p["bits"]):
            if p["direction"] != "output" and not NEW(n): col[b] = H("port", n, i)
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
    ports = {n: [seen(b) for b in p["bits"]] for n, p in mod["ports"].items() if p["direction"] == "output" and not NEW(n)}
    return out, ports, len(cells), names, wrong(mod)
a, b = colours(sys.argv[1]), colours(sys.argv[2])
diff = sum(((a[0] - b[0]) + (b[0] - a[0])).values()) + sum(a[1].get(k) != b[1].get(k) for k in set(a[1]) | set(b[1]))
for x, y in ((a, b), (b, a)):
    for k in list(x[0] - y[0])[:5]: print("       only in one:", x[3][k])
for x in b[4]: print("      ", x)
print(f"       {a[2]} and {b[2]} cells, {diff} that differ")
sys.exit(diff != 0 or len(b[4]) != 0)
