/*

 Copyright (c) 2021 Paul Honig

 Permission is hereby granted, free of charge, to any person obtaining a copy
 of this software and associated documentation files (the "Software"), to deal
 in the Software without restriction, including without limitation the rights
 to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the Software is
 furnished to do so, subject to the following conditions:

 The above copyright notice and this permission notice shall be included in
 all copies or substantial portions of the Software.

 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY
 FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
 THE SOFTWARE.

 */

// The OSD firmware's I2C master (fw/ctrl/i2c.c): a queue of seven commands, one transfer at a time.
//
// Read, addr[3:2]
//   00  the byte of the last READ; takes it (status bit 2)
//   01  status: 0 queue empty, 1 queue full, 2 no byte read, 4 busy, 6 bus active, 10 ext_int
//   10  the clock divider
//   11  ID, 1337
//
// Write, any address: [11:8] command, [7:0] data
//   1  READ       (repeated) START, address, one byte, NAK, STOP
//   2  WRITE      one byte; before it START and the address if the bus is not ours yet
//   5  STOP
//   b  SET_ADDR   device address in [7:1], for the next START
//   c  SET_SCL_L  divider, a quarter of a bit less one in clocks (its high byte, command d, is ignored)
//   f  RESET      bus recovery: nine clocks with SDA released, then STOP.  A slave left in the middle of a byte
//                 (two masters on the ADV7511's bus) holds SDA low until it is clocked out of it.
//                 Commands that still wait are dropped
//   others: nothing
// A command written into a full queue is dropped.
//
// Acknowledges are not looked at.  A slave that holds SCL low is waited for, and so is another master.
// Bench: sim/i2c_recovery/run.sh

module i2c_master_mmio (
    input  wire          clk,
    input  wire          rst,

    input  wire  [15:0]  d,
    output reg   [15:0]  q,

    output reg           interrupt,      // a command queue has been worked off; a read of interrupt_select clears it

    input  wire  [31:2]  addr,
    input  wire          i2c_select,
    input  wire          interrupt_select,
    input  wire          req,
    input  wire          wr,

    // open drain: _t = 0 pulls the line low
    input  wire          scl_i,
    output wire          scl_o,
    output reg           scl_t,
    input  wire          sda_i,
    output wire          sda_o,
    output reg           sda_t,

    // an interrupt line from a device on the bus (the ADV7511's INT, active
    // high), readable in the status register so the firmware only has to
    // talk I2C when the device asks for it
    input  wire          ext_int
);

localparam [3:0] CMD_READ = 4'h1, CMD_WRITE = 4'h2, CMD_STOP = 4'h5, CMD_SET_ADDR = 4'hb, CMD_SET_SCL_L = 4'hc, CMD_RESET = 4'hf;

assign scl_o = 1'b0;
assign sda_o = 1'b0;

// inputs into this clock domain
reg [1:0] scl_s = 2'b11, ext_s = 2'b00;
reg [2:0] sda_s = 3'b111;
reg       active = 1'b0;                 // between a START and a STOP on the bus, anybody's

// the queue; a command stays at its head until it is done
reg [11:0] fifo [0:7];
reg  [2:0] wp = 3'd0, rp = 3'd0;
wire [2:0] wp_next = wp + 3'd1;
wire       empty = wp == rp;
wire       full  = wp_next == rp;
wire [3:0] cmd = fifo[rp][11:8];
wire [7:0] dat = fifo[rp][7:0];
reg        req_d = 1'b0;
wire       strobe = i2c_select && req && !req_d;
wire       flush = d[11:8] == CMD_RESET;               // takes the place of all that waits behind the command being done
wire [2:0] slot  = flush ? rp + {2'd0, !empty} : wp;   // (in a full queue wp is the free place: what goes there is lost)

// what is left of the command, done from left to right; each of them is made of slots of four quarters
reg        act = 1'b0, st_start = 1'b0, st_addr = 1'b0, st_byte = 1'b0, st_stop = 1'b0;
reg        own = 1'b0;                   // we have sent START and not yet STOP; SCL is low between commands
reg        have = 1'b0;
reg  [6:0] dev = 7'd0;
reg  [7:0] prescale = 8'hff, div = 8'd0, sh = 8'd0;
reg  [1:0] phase = 2'd0;
reg  [3:0] bitn = 4'd0;
reg        din = 1'b0;
wire       any  = st_start || st_addr || st_byte || st_stop;
wire       rd   = cmd == CMD_READ;

always @(posedge clk) begin
    scl_s <= {scl_s[0], scl_i};
    sda_s <= {sda_s[1:0], sda_i};
    ext_s <= {ext_s[0], ext_int};
    req_d <= req;
    if (scl_s[1] && sda_s[2] != sda_s[1]) active <= sda_s[2];

    if (interrupt_select && !wr) interrupt <= 1'b0;

    if (strobe && wr) begin
        fifo[slot] <= d[11:0];
        if (flush || !full) wp <= slot + 3'd1;
        if (flush) active <= 1'b0;                     // a stuck slave can hide our STOP: do not wait for it
    end
    if (strobe && !wr && addr[3:2] == 2'b00) have <= 1'b0;
    if (i2c_select && req && !wr)
        case (addr[3:2])
            2'b00:   q <= {8'h00, sh};
            2'b01:   q <= {5'd0, ext_s[1], 3'd0, active, 1'b0, !empty, 1'b0, !have, full, empty};
            2'b10:   q <= {8'h00, prescale};
            default: q <= 16'h1337;
        endcase

    // the lines
    if (st_start) begin
        sda_t <= !phase[1];
        scl_t <= phase == 2'd0 ? !own : phase != 2'd3;
    end else if (st_addr || st_byte) begin
        sda_t <= bitn[3] || sh[7];
        scl_t <= ^phase;
    end else if (st_stop) begin
        sda_t <= phase[1];
        scl_t <= |phase;
    end else begin
        sda_t <= 1'b1;
        scl_t <= !own;
    end

    // the commands
    if (!any) begin
        div <= prescale;
        if (act) begin
            act <= 1'b0;
            rp  <= rp + 3'd1;
            if (rp + 3'd1 == wp) interrupt <= 1'b1;
        end else if (!empty) begin
            act      <= 1'b1;
            sh       <= cmd == CMD_WRITE ? dat : 8'hff;
            st_start <= rd || (cmd == CMD_WRITE && !own);
            st_addr  <= rd || (cmd == CMD_WRITE && !own);
            st_byte  <= rd || cmd == CMD_WRITE || cmd == CMD_RESET;
            st_stop  <= rd || (cmd == CMD_STOP && own) || cmd == CMD_RESET;
            if (rd) have <= 1'b0;
            if (cmd == CMD_SET_ADDR)  dev      <= dat[7:1];
            if (cmd == CMD_SET_SCL_L) prescale <= dat;
        end
    end else if (scl_t && !scl_s[1]) begin
        // somebody else holds the clock
    end else if (st_start && !own && active && !phase[1]) begin
        div   <= prescale;                             // ... or the bus: START half a bit after its STOP
        phase <= 2'd0;
    end else if (div != 8'd0) begin
        div <= div - 8'd1;
    end else begin
        div   <= prescale;
        phase <= phase + 2'd1;
        if (phase == 2'd2) din <= sda_s[1];
        if (phase == 2'd3) begin
            if (st_start) begin
                st_start <= 1'b0;
                own      <= 1'b1;
                sh       <= {dev, rd};
            end else if (st_addr || st_byte) begin
                bitn <= bitn + 4'd1;
                if (!bitn[3]) sh <= {sh[6:0], din};
                else begin
                    bitn <= 4'd0;
                    if (st_addr) begin
                        st_addr <= 1'b0;
                        sh      <= rd ? 8'hff : dat;
                    end else begin
                        st_byte <= 1'b0;
                        if (rd) have <= 1'b1;
                    end
                end
            end else begin
                st_stop <= 1'b0;
                own     <= 1'b0;
            end
        end
    end

    if (rst) begin
        {act, st_start, st_addr, st_byte, st_stop, own, have, active, interrupt} <= 9'd0;
        {wp, rp, phase, bitn} <= 12'd0;
        prescale <= 8'hff;
        scl_t    <= 1'b1;
        sda_t    <= 1'b1;
    end
end

endmodule
