#!/usr/bin/env python3
"""Verilog stubs of COMPONENTs and ENTITYs in a VHDL file, for yosys: whole.py <file.vhd> <name> ... (whole.sh)"""
import re, sys
text = open(sys.argv[1]).read()
for name in sys.argv[2:]:
    body = re.search(r"(?:COMPONENT|ENTITY)\s+%s\s+IS(.*?)END (?:COMPONENT|ENTITY|%s)" % (name, name), text, re.S | re.I)[1]
    body = re.sub(r"--[^\n]*", "", body)
    start = re.search(r"\bPORT\s*\(", body, re.I)
    generics = re.findall(r"(\w+)\s*:\s*\w+", body[:start.start()])
    body = body[start.end():]
    ports = re.findall(r"(\w+)\s*:\s*(in|out|buffer)\s+(?:std_u?logic|unsigned|signed)(?:_vector)?(?:\s*\((\d+) downto (\d+)\))?", body, re.I)
    print("(* blackbox *) module %s %s(%s);\nendmodule" % (name, "#(parameter %s) " % ", ".join(g + " = 0" for g in generics) if generics else "", ", ".join(
        "%s %s%s" % ("input" if d.lower() == "in" else "output", "[%s:%s] " % (h, l) if h else "", n) for n, d, h, l in ports)))
