//--------------------------------------------------------------------------//
// store_rules.sv - no store of the CPU to the DDR3 may get lost, be        //
// overlooked or come out of order, checked in every clock (sim/ap080_port, //
// sim/kick).  For every byte it keeps the stores that the CPU has been     //
// told are done, until the controller takes that value or a later one.     //
//   1  wr_idle, the fence of Honig and Natty, is high only with none left  //
//   2  a reset of the CPU loses none: what is left then is written within  //
//      LATE clocks                                                         //
//   3  none stays behind for ever: OLD clocks.  (A line that is stored to  //
//      without a pause stays in ddr3_fastram's combine buffer)             //
//   4  the controller takes no value that is not a store's, nor an older   //
//      one than it has                                                     //
//--------------------------------------------------------------------------//
module store_rules #(parameter int LATE = 10000, OLD = 20000)(
	input logic        clk, on,                // on: the RAM controllers run (not in a hard reset)
	input logic        nreset, wr_idle,
	input logic        s_ack, input logic [1:0] s_size, input logic [27:0] s_addr, input logic [31:0] s_data,    // a store, as the CPU gave it
	input logic        w_ack, input logic [15:0] w_be, input logic [31:0] w_addr, input logic [127:0] w_data     // a write that the controller takes
);
typedef logic [7:0] vals_t [$];
vals_t      val [int];                       // the stores that are left, the last one behind
longint     at  [int];                       // the last one's clock
logic [7:0] mem [int];                       // what the controller took last
logic [7:0] ev  [int];                       // DDR3_POST = 0: the controller may take a byte a few clocks before the CPU has its answer
longint     et  [int];
bit         es  [int];                       // ... it was that already: then no store has to come
longint     t = 0, n = 0, fences = 0, trst = 0;
int         most = 0;
logic       nr_q = 1'b0, idle_q = 1'b0;
task automatic bad(input string s, input int a);
	$display("STORE RULE broken at %0t: %s: %h (%0d bytes left)", $time, s, a, val.num());
	$fatal(1);
endtask
always @(posedge clk) if (!on) begin val.delete(); at.delete(); mem.delete(); ev.delete(); et.delete(); nr_q <= 1'b0; end
else begin
	int a, len, k;
	int gone [$];                              // (static: emptied before each use)
	logic [7:0] v;
	t <= t + 1; nr_q <= nreset; idle_q <= wr_idle;
	if (wr_idle && !idle_q) fences <= fences + 1;
	if (wr_idle && val.num() != 0) begin void'(val.first(a)); bad("wr_idle before a store is written", a); end
	if (w_ack) for (int i = 0; i < 16; i++) if (w_be[i]) begin
		a = int'({w_addr[27:4], 4'(i) ^ 4'd1});          // lane 0 is the low byte of the first word: address 1
		v = w_data[8 * i +: 8];
		k = -1;
		if (val.exists(a)) foreach (val[a][j]) if (val[a][j] == v) k = j;
		if (k >= 0) begin
			repeat (k + 1) void'(val[a].pop_front());
			if (val[a].size() == 0) begin val.delete(a); at.delete(a); end
			mem[a] = v;
		end
		else begin es[a] = mem.exists(a) && mem[a] == v; ev[a] = v; et[a] = t; end     // no such store: it must come in the next clocks, or the byte is what it was
	end
	if (s_ack) begin
		len = s_size == 2'd0 ? 1 : s_size == 2'd1 ? 2 : 4;
		for (int i = 0; i < len; i++) begin
			a = int'(s_addr) + i;
			v = s_data[8 * (len - 1 - i) +: 8];
			if (ev.exists(a) && ev[a] == v && t - et[a] < 8) begin mem[a] = v; ev.delete(a); et.delete(a); end
			else begin val[a].push_back(v); at[a] = t; end
		end
		n <= n + 1;
		// the core's bus unit cuts a misaligned store into aligned pieces, so ap040_ram_seq never has a second unit to write; when this
		// comes, plant a fault that ends wpend after the first unit and see it found in a reset
		if ((s_size == 2'd1 && s_addr[0]) || (s_size >= 2'd2 && s_addr[1:0] != 0)) bad("a misaligned store on the port, not tested yet", int'(s_addr));
	end
	if (val.num() > most) most <= val.num();
	if (nr_q && !nreset) trst <= t;
	if (!nreset) begin ev.delete(); et.delete(); end       // (a reset may take the answer)
	if (et.num() != 0) begin
		gone.delete();
		foreach (et[i]) if (t - et[i] >= 8) begin
			if (!es[i]) bad(mem.exists(i) ? "an old or a wrong value written" : "a byte written that nobody stored", i);
			gone.push_back(i);
		end
		foreach (gone[j]) begin ev.delete(gone[j]); et.delete(gone[j]); end
	end
	if (t[5:0] == 0) foreach (at[i]) begin
		if (trst != 0 && at[i] <= trst && t > trst + LATE) bad("a store lost in a reset", i);
		if (t > at[i] + OLD) bad("a store that never got to the controller", i);
	end
end
final $display("store rules: %0d stores, %0d bytes under way at the most, %0d fences", n, most, fences);
endmodule
