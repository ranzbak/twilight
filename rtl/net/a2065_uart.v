// a2065_uart -- the A2065's serial port: 8N1, a 4 KB receive and a 2 KB send FIFO in block RAM.
//
// Baud = clk x step / 2^13 (28.359 MHz: 33 -> 114.2 k, 578 -> 2.0009 M): a phase counter each way.  The receiver starts its own
// at the start bit's edge, so it samples within a clock of the middle of a bit and takes a sender that is 2 % off at 2 Mbaud.
// The receiver always runs; without tx_ena the sender and its FIFO are held empty.
module a2065_uart (
	input             clk,
	input             rst,
	input             rxd,
	output            txd,
	input             tx_ena,
	input      [10:0] step,
	// receive: rx_q is the oldest byte from the clock after rx_lvl counts it; after a pop the next one follows a clock later
	input             rx_pop,       // only with rx_lvl > 0
	input             rx_flush,
	output reg  [7:0] rx_q,
	output     [12:0] rx_lvl,
	output            rx_idle,      // no byte began for 20 bit times
	output            err_frame,    // one clock: no stop bit, byte dropped
	output            err_full,     // one clock: no room, byte dropped
	// send
	input             tx_push,      // without room the byte is dropped
	input       [7:0] tx_d,
	output     [11:0] tx_free,
	output            tx_busy       // bytes waiting or the line still sending, stop bit included
);

// ------------------------------------------------------------------ receive
(* async_reg = "true" *) reg [1:0] rx_s = 2'b11;
reg         rx_last = 1'b1, rx_act = 1'b0;
reg  [12:0] rx_phase = 13'd0;
reg   [3:0] rx_bit;                                        // 0 start, 1..8 data, 9 stop
reg   [7:0] rx_sh;
reg   [4:0] rx_quiet;                                      // bit times without a byte, up to 20
reg  [12:0] rx_w, rx_r;
(* ram_style = "block" *) reg [7:0] rx_mem [0:4095];

wire        rx_start = !rx_act && rx_last && !rx_s[1];
wire [13:0] rx_sum   = {1'b0, rx_start ? 13'h1000 : rx_phase} + step;
wire        rx_tick  = rx_sum[13];
wire        rx_end   = rx_act && rx_tick && rx_bit == 4'd9;
assign rx_lvl    = rx_w - rx_r;
assign rx_idle   = rx_quiet == 5'd20;
assign err_frame = rx_end && !rx_s[1];
assign err_full  = rx_end && rx_s[1] && rx_lvl[12];
wire        rx_push  = rx_end && rx_s[1] && !rx_lvl[12];

always @(posedge clk) begin
	rx_s     <= {rx_s[0], rxd};
	rx_last  <= rx_s[1];
	rx_phase <= rx_sum[12:0];
	if (rx_start) begin
		rx_act <= 1'b1;
		rx_bit <= 4'd0;
	end else if (rx_act && rx_tick) begin
		rx_bit <= rx_bit + 4'd1;
		if (rx_bit == 4'd9 || (rx_bit == 4'd0 && rx_s[1])) rx_act <= 1'b0;   // done, or it was no start bit
		if (rx_bit != 4'd9) rx_sh <= {rx_s[1], rx_sh[7:1]};
	end
	if (rx_act)                    rx_quiet <= 5'd0;
	else if (rx_tick && !rx_idle)  rx_quiet <= rx_quiet + 5'd1;

	if (rx_push) begin
		rx_mem[rx_w[11:0]] <= rx_sh;
		rx_w <= rx_w + 13'd1;
	end
	rx_q <= rx_mem[rx_r[11:0]];
	if (rx_flush)    rx_r <= rx_w;
	else if (rx_pop) rx_r <= rx_r + 13'd1;
	if (rst) begin
		rx_act   <= 1'b0;
		rx_quiet <= 5'd0;
		rx_w     <= 13'd0;
		rx_r     <= 13'd0;
	end
end

// ------------------------------------------------------------------ send
reg  [12:0] tx_phase = 13'd0;
reg   [8:0] tx_sh;                                         // [0] is the line
reg   [3:0] tx_cnt;                                        // bits after this one, the stop bit included
reg         tx_act, tx_rdy;                                // a byte on the line; tx_q is the oldest byte
reg  [11:0] tx_w, tx_r;
reg   [7:0] tx_q;
(* ram_style = "block" *) reg [7:0] tx_mem [0:2047];

wire [13:0] tx_sum = {1'b0, tx_phase} + step;
wire        tx_put = tx_push && |tx_free;
assign tx_free = {~tx_r[11], tx_r[10:0]} - tx_w;
assign tx_busy = tx_act || !tx_free[11];
assign txd     = tx_sh[0];

always @(posedge clk) begin
	tx_phase <= tx_sum[12:0];
	tx_rdy   <= !tx_free[11];                              // a clock late: tx_q has the byte then; bytes are 10 ticks apart
	tx_q     <= tx_mem[tx_r[10:0]];
	if (tx_put) begin
		tx_mem[tx_w[10:0]] <= tx_d;
		tx_w <= tx_w + 12'd1;
	end
	if (tx_sum[13]) begin
		if (tx_cnt != 4'd0) begin
			tx_sh  <= {1'b1, tx_sh[8:1]};
			tx_cnt <= tx_cnt - 4'd1;
		end else begin
			tx_act <= tx_rdy;
			if (tx_rdy) begin
				tx_sh  <= {tx_q, 1'b0};
				tx_cnt <= 4'd9;
				tx_r   <= tx_r + 12'd1;
			end
		end
	end
	if (rst || !tx_ena) begin
		tx_sh  <= 9'h1ff;
		tx_cnt <= 4'd0;
		tx_act <= 1'b0;
		tx_rdy <= 1'b0;
		tx_w   <= 12'd0;
		tx_r   <= 12'd0;
	end
end

endmodule
