// The Toccata card against what UAE's emulation (sndboard.cpp) and the AD1848
// data sheet do.  Every case is something the card once did differently;
// run.sh old shows that the card of a4961d8b fails them.
`timescale 1ns/1ps
module toccata_tb;

localparam int CLK = 28_359_380;

logic clk = 0, rst = 1, hsync = 0, rd = 0, hwr = 0, lwr = 0, sel = 0, toc_int;
logic [15:0] addr = 0, din = 0, dout;
logic signed [15:0] left, right;

`ifdef NETLIST                             // Vivado's circuit: no parameters, and slow to simulate
localparam int RECORDS = 4;
toccata dut (
`else
localparam int RECORDS = 30;
toccata #(.CLK_FREQUENCY(CLK)) dut (
`endif
    .clk(clk), .rst(rst), .hsync(hsync), .data_in(din), .data_out(dout), .addr(addr[15:1]),
    .rd(rd), .hwr(hwr), .lwr(lwr), .sel(sel), .toc_int(toc_int), .out_left(left), .out_right(right));

always #5 clk = ~clk;
int line = 0;
always @(posedge clk) begin line <= line == 299 ? 0 : line + 1; hsync <= line < 20; end

int fails = 0;
task automatic check(input string name, input int got, input int want);
    if (got === want) $display("  ok   %s", name);
    else begin fails++; $display("FAIL   %s: %0d (%h), want %0d (%h)", name, got, got, want, want); end
endtask
task automatic clocks(input int n); repeat (n) @(negedge clk); endtask

task automatic wbyte(input int a, input int v);
    addr = 16'(a); din = {2{8'(v)}}; sel = 1; hwr = ~a[0]; lwr = a[0];
    clocks(4); hwr = 0; lwr = 0; clocks(1); sel = 0; clocks(2);
endtask
task automatic wword(input int a, input int v);
    addr = 16'(a); din = 16'(v); sel = 1; hwr = 1; lwr = 1;
    clocks(4); hwr = 0; lwr = 0; clocks(1); sel = 0; clocks(2);
endtask
task automatic rbyte(input int a, output int v);
    addr = 16'(a); sel = 1; rd = 1; clocks(4); v = a[0] ? dout[7:0] : dout[15:8];
    rd = 0; clocks(1); sel = 0; clocks(2);
endtask
task automatic wreg(input int i, input int v); wbyte('h6001, i); wbyte('h6801, v); endtask
task automatic rreg(input int i, output int v); wbyte('h6001, i); rbyte('h6801, v); endtask

// The start of playback as toccata.library does it, the format given last
task automatic start(input int fmt, input int bytes, input int value);
    wreg(9, 0); wbyte(0, 2); clocks(10); wbyte(0, 1); clocks(4); wbyte(0, 'h11);
    repeat (bytes) wbyte('h2000, value);
    wreg(8, fmt); wreg(6, 0); wreg(7, 0); wbyte(0, 'h95); wreg(9, 1);
endtask
task automatic wait_int(input int limit, output int came);
    int n = 0; while (!toc_int && n < limit) begin clocks(1); n++; end came = int'(toc_int);
endtask
// Clocks until the samples i and i+1, both sides counting
task automatic rate(input int fmt, output int hz);
    int n = 0, t = 0, first = 0; logic signed [15:0] was;
    wreg(9, 0); wbyte(0, 2); clocks(10); wbyte(0, 1); clocks(4); wbyte(0, 'h11);
    for (int i = 0; i < 40; i++) wbyte('h2000, i * 3 + 1);
    wreg(8, fmt); wreg(6, 0); wreg(7, 0); wbyte(0, 'h95); wreg(9, 1);
    was = left;
    while (n < 31 && t < 400000) begin
        clocks(1); t++;
        if (left !== was) begin was = left; if (n == 0) first = t; n++; end
    end
    hz = n < 31 ? 0 : int'((longint'(CLK) * 30 + (t - first) / 2) / (t - first));
endtask

int v, w, n;
initial begin
    clocks(40); rst = 0; clocks(20);

    // registers
    wreg(13, 'h55); wreg(9, 'h1b); rst = 1; clocks(2); rst = 0; clocks(20);
    rbyte('h6001, v);                     check("a short reset: the index", v, 'h40);
    n = 0; for (int i = 0; i < 16; i++) begin rreg(i, v); n = n * 31 + v; end
    w = 0; for (int i = 0; i < 16; i++) w = w * 31 + (i >= 2 && i <= 7 ? 'h80 : i == 9 ? 'h10 : i == 12 ? 'h0a : 0);
                                          check("... and all registers", n, w);
    wreg(3, 'h88); rreg(3, v);            check("register 3 is an ordinary register", v, 'h88);
    wreg(12, 'hff); rreg(12, v);          check("register 12 is the revision", v, 'h0a);
    wreg(6, 'h05); wreg(7, 'h86); wreg(9, 'h10);
    wbyte(0, 1); wbyte(0, 'h11); rreg(6, v);
    check("the board status does not mute", v, 'h05);
    wbyte(0, 'h95); rreg(7, v);           check("... or unmute", v, 'h86);
    rreg(9, v);                           check("... and does not start the codec", v, 'h10);
    wbyte(0, 1);

    // autocalibration, twice without a change of ACAL; the library waits for
    // the bit with interrupts off
    for (int k = 0; k < 2; k++) begin
        wreg(9, 'h18); wbyte('h6001, 11); n = 0; v = 0;
        while (!v[5] && n < 3000) begin rbyte('h6801, v); n++; end
        w = v; while (v[5] && n < 6000) begin rbyte('h6801, v); n++; end
        check(k == 0 ? "autocalibration" : "autocalibration, ACAL set already", 32'(w[5]) * 2 + 32'(v[5]), 2);
    end

    // the format written after the first samples keeps them
    start('h5b, 800, 'h40);               // 22.05 kHz, 16 bit stereo; before it mono, 8 bit
    wait_int(400000, v);                  check("samples from before the format: interrupt", v, 1);
    check("... and sound", int'(left), 'h4040);
    rbyte(0, v);                          check("status: playback half empty", v, 'h08);
    clocks(200);                          check("reading the status takes the interrupt away", int'(toc_int), 0);
    wait_int(3000, v);                    check("... and a sample later it is back", v, 1);
    repeat (512) wbyte('h2000, 'h40);     check("filling the FIFO takes it away", int'(toc_int), 0);
    clocks(3000);                         check("... for good", int'(toc_int), 0);

    // a FIFO write without the playback bit, and order of a word
    wreg(9, 0); wbyte(0, 1); wbyte('h2000, 'h7f); wbyte(0, 'h11);
    repeat (300) wword('h2000, 'h3412);   // 16 bit low byte first: $1234
    wreg(8, 'h4b); wbyte(0, 'h95); wreg(9, 1); clocks(3000);
    check("a word is its high byte first, no byte from before", int'(left), 'h1234);

    // 16-bit mono with an odd number of bytes: no half samples
    start('h4b, 3, 'h20); clocks(6000);   check("without data: silence", int'(left), 0);
    rreg(11, v);                          check("... and the underrun bit", v & 'h40, 'h40);
    wbyte('h2000, 'h21); clocks(1400);
    wreg(9, 0); rreg(11, v);              check("no underrun bit when stopped", v & 'h40, 0);

    // volume, 1.5 dB a step, and mute.  $4000 = 16384
    start('h4b, 0, 0); repeat (500) wword('h2000, 'h0040); clocks(3000);
    check("volume 0", int'(left), 16384);
    wreg(6, 4); wreg(7, 20); clocks(20);
    check("volume -6 dB", int'(left), 8211);
    check("volume -30 dB", int'(right), 518);
    wreg(6, 'h84); clocks(20);            check("mute", int'(left), 0);
    wreg(9, 0); clocks(20);               check("silence when stopped", int'(right), 0);

    // sample rates (Hz)
    rate('h06, v);                        check("32 kHz within 0.1 %", int'(v > 31968 && v < 32032), 1);
    rate('h0b, v);                        check("44.1 kHz within 0.1 %", int'(v > 44056 && v < 44144), 1);

    // recording: interrupts keep coming when the FIFO is read, and it is silence
    wreg(9, 0); wreg(8, 'h5d); wbyte(0, 1); wbyte(0, 'h4d); wreg(9, 2); w = 0; n = 0;
    for (int k = 0; k < RECORDS; k++) begin
        wait_int(200000, v); w += v;
        rbyte(0, v); if (v == 'h04) n++;
        repeat (512) begin rbyte('h2000, v); if (v != 0) n = -100; end
        clocks(8000);
    end
    check("recording: interrupts keep coming", w, RECORDS);
    check("... with status 4 and silence", n, RECORDS);
    wreg(8, 'h1d); rbyte('h2000, v);       check("silence in 8 bit is $80", v, 'h80);

    if (fails == 0) $display("=== PASS"); else $display("=== FAIL: %0d", fails);
    $finish;
end
initial begin #400_000_000 $display("=== FAIL: timeout"); $finish; end
endmodule
