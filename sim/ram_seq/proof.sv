// proof.sh: the two versions side by side.  The assertions behind "how the two states belong together" make it inductive.
module top #(parameter AW = 26, parameter N = 1) (input clk, reset, req, we, ir, gate, hit, u_ack, line, take, l_ack, lw,
	input [1:0] size, input [AW-1:0] addr, input [31:0] wdata, u_rdat, input [3:0] blk, input [127:0] l_rdat);
	localparam IDLE = 0, LAUNCH = 1, WAIT = 2, GAP = 3, LREQ = 5, LBEAT = 6;
	wire o_ack, o_wpend, o_req, o_we, o_ir, o_burst, o_lreq, o_lw, o_idle, n_ack, n_wpend, n_req, n_we, n_ir, n_burst, n_lreq, n_lw, n_idle;
	wire [31:0] o_rdata, o_wdat, n_rdata, n_wdat; wire [AW-1:1] o_wadr, n_wadr; wire [3:0] o_bs, n_bs;
	wire [2:0] o_st, n_st, left, pos; wire [AW-1:0] cur; wire [31:0] wsh, o_rbuf, n_rbuf; wire [1:0] o_sz, n_sz, o_bcnt, n_bcnt, o_bidx, n_bidx, o_nblk, n_nblk;
	wire o_armed, n_armed, odd, last, second, o_v1, n_v1; wire [2:0] more;
	old o (.clk, .reset, .req, .we, .ir, .size, .addr, .wdata, .gate, .hit, .u_rdat, .u_ack, .line, .blk, .take, .l_ack, .l_rdat, .lw,
		.ack(o_ack), .wpend(o_wpend), .rdata(o_rdata), .u_req(o_req), .u_we(o_we), .u_ir(o_ir), .u_wadr(o_wadr), .u_bs(o_bs), .u_wdat(o_wdat), .burst(o_burst), .l_req(o_lreq), .u_lw(o_lw), .idle(o_idle),
		.st(o_st), .armed(o_armed), .cur, .left, .pos, .wsh, .rbuf(o_rbuf), .sz_r(o_sz), .v1(o_v1), .bcnt(o_bcnt), .bidx(o_bidx), .nblk(o_nblk));
	new n (.clk, .reset, .req, .we, .ir, .size, .addr, .wdata, .gate, .hit, .u_rdat, .u_ack, .line, .blk, .take, .l_ack, .l_rdat, .lw,
		.ack(n_ack), .wpend(n_wpend), .rdata(n_rdata), .u_req(n_req), .u_we(n_we), .u_ir(n_ir), .u_wadr(n_wadr), .u_bs(n_bs), .u_wdat(n_wdat), .burst(n_burst), .l_req(n_lreq), .u_lw(n_lw), .idle(n_idle),
		.st(n_st), .armed(n_armed), .odd, .last, .second, .more, .rbuf(n_rbuf), .sz_r(n_sz), .v1(n_v1), .bcnt(n_bcnt), .bidx(n_bidx), .nblk(n_nblk));

	reg up = 0; always @(posedge clk) up <= 1;          // the first clock is a reset
	function [7:0] b(input [31:0] w, input [2:0] i); b = w[31 - 8*i[1:0] -: 8]; endfunction    // byte i from the left

	wire [2:0] len = n_sz == 0 ? 1 : n_sz == 1 ? 2 : 4;
	wire [2:0] win = (last ? 3'd2 : 3'd4) - odd;
	wire [2:0] n1  = len < win ? len : win;              // bytes of the first unit
	wire       split = len > win;
	wire [0:4] m = {5'b11111 << (5 - len)} >> odd;       // the lanes that the operand covers
	wire [2:0] rest = len - n1;
	wire       unit = n_st == LAUNCH || n_st == WAIT || n_st == GAP, over = n_st == GAP || (n_st == LAUNCH && !n_armed);   // over: the first unit is done, the second's fields are not out
	wire       lines = n_st == LREQ || n_st == LBEAT;
	reg r1 = 0; always @(posedge clk) r1 <= reset;
	wire [AW-1:1] next = second ? n_wadr : n_wadr + (last ? 1 : 2);     // it wraps
	wire fields = n_st != IDLE || (n_lw && r1 && reset);         // an access or lw has put them out (without one they need no reset)
	integer i;
	always @* begin
		assume (up || !reset);
		assume (!(lw && req));                                                       // the port's rule
		assume (!(line && !we) || (addr[1:0] == 0 && size[1]));                       // a line starts at a long word
		if (up) begin
			assert ({o_ack, o_wpend, o_req, o_we, o_ir, o_burst, o_lreq, o_idle, o_lw, o_bs} == {n_ack, n_wpend, n_req, n_we, n_ir, n_burst, n_lreq, n_idle, n_lw, n_bs});
			assert (!fields || o_wadr == n_wadr);
			for (i = 0; i < 4; i = i + 1) assert (!fields || !n_bs[3 - i] || b(o_wdat, i) == b(n_wdat, i));
			assert (!(n_ack && req && !n_we) || o_rdata == n_rdata);

			// how the two states belong together
			assert ({o_st, o_armed} == {n_st, n_armed}); assert (!(unit || lines || (n_ack && !n_we)) || o_sz == n_sz);
			assert (N == 1 || o_bcnt == n_bcnt); assert (N != 2 || {o_v1, o_nblk} == {n_v1, n_nblk}); assert (N != 3 || o_bidx == n_bidx);
			assert (n_st != 4 && n_st != 7 && (N != 1 || !lines)); assert (!(unit && second && !n_armed));
			assert (n_st != WAIT || n_armed); assert (n_st != GAP || !n_armed);
			assert (n_req == (n_st == WAIT) && (!n_lreq || (n_st == LREQ && n_bcnt == 0 && !n_ack && !(N == 2 && n_v1))) && (N != 3 || n_lreq == (n_st == LREQ)));
			if (unit) begin
				assert (n_bs == (second ? (last ? {m[2:4], 1'b0} : {m[4], 3'b0}) : last ? {m[0:1], 2'b0} : m[0:3]));
				assert (!n_ack || (N == 2 && n_we));
				for (i = 0; i < 4; i = i + 1) if (i < len) assert (b(wsh, i) == b(n_wdat, (i + odd + (second && last ? 2 : 0)) & 3));
				if (!second && !over) begin
					assert (cur == {n_wadr, odd} && pos == 0 && left == len && last == (&n_wadr[3:1]));
					assert (more == (!split ? 0 : last ? (rest == 1 ? 3'b100 : rest == 2 ? 3'b110 : 3'b111) : 3'b100));
				end else begin
					assert (split && pos == n1 && left == rest);
					assert (cur[0] == 0 && cur[AW-1:1] == next);
					assert (more == (second ? 0 : last ? (rest == 1 ? 3'b100 : rest == 2 ? 3'b110 : 3'b111) : 3'b100));
					assert (second || last == (&n_wadr[3:1]));
					assert (!second || (last ? n_wadr[3:1] == 0 : n_wadr[3:1] != 1));
					for (i = 0; i < 4; i = i + 1) if (i < n1) assert (b(o_rbuf, i) == b(n_rbuf, (i + odd) & 3));
				end
			end
			if (lines) begin
				assert (cur[1:0] == 0 && pos == 0 && left == 4 && n_sz[1] && !odd && !second && !n_we);
				assert (!(n_ack || (N == 2 && n_v1)) || o_rbuf == n_rbuf);
			end
		end
	end
endmodule
