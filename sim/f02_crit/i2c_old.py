#!/usr/bin/env python3
# makes the sender of 80296510^ readable for ghdl --synth: the Verilog master as a component.  i2c_old.py <in.vhd> <out.vhd>
import re, sys
s = open(sys.argv[1]).read().replace('i2c_sender', 'snd_old')
i = lambda n, w=0: '      %s : in %s' % (n, 'std_logic' if not w else 'std_logic_vector(%d downto 0)' % (w - 1))
o = lambda n, w=0: i(n, w).replace(': in', ': out')
ports = [i('clk'), i('rst'), i('cmd_address', 7)] + [i('cmd_' + x) for x in ('start', 'read', 'write', 'write_multiple', 'stop', 'valid')] + [
    o('cmd_ready'), i('data_in', 8), i('data_in_valid'), o('data_in_ready'), i('data_in_last'), o('data_out', 8), o('data_out_valid'),
    i('data_out_ready'), o('data_out_last'), i('scl_i'), o('scl_o'), o('scl_t'), i('sda_i'), o('sda_o'), o('sda_t'), o('busy'), o('bus_control'),
    o('bus_active'), o('missed_ack'), i('prescale', 16), i('stop_on_idle')]
s = s.replace('\nbegin\n', '\n  component i2c_master is port (\n%s);\n  end component;\nbegin\n' % ';\n'.join(ports), 1).replace('entity work.i2c_master', 'i2c_master', 1)
open(sys.argv[2], 'w').write(s)
