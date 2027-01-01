#!/usr/bin/env python3
"""rules.py <store_rules.sv> <out>: the same rules without its false alarm: a byte stored as 00, 37, 00 and written 00, 37: the checker took the first 00 for the last one, and called the 37 old."""
import sys
t = open(sys.argv[1]).read()
for a, b in (("if (val[a][j] == v) k = j;", "if (k < 0 && val[a][j] == v) k = j;"),
	("if (val[a].size() == 0) begin val.delete(a); at.delete(a); end", "if (val[a].size() == 0) begin val.delete(a); at.delete(a); end else if (val[a][val[a].size() - 1] == v) at.delete(a);   // perhaps the last one: no longer waited for, but kept"),
	("if (wr_idle && val.num() != 0) begin void'(val.first(a));", "if (wr_idle && at.num() != 0) begin void'(at.first(a));")):
	assert t.count(a) == 1, a
	t = t.replace(a, b)
open(sys.argv[2], "w").write(t)
