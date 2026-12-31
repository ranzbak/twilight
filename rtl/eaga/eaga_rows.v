// EAGA: where each row of the picture is (plan/complete/eaga.md, S02).
//
// Row 0 is at base, each next one step on; row number split is at sbase (the
// driver's lower screen, always in the card).  Step: the driver gives it whole
// (step_own, unsigned); a program gives the bytes to skip after a row (signed), and
// the row's own length is added a clock later, by the same adder.
// Addresses are DDR3 bytes, 28 bits.
//
// Frame start (reset_n low) takes base and split as they are at its end: hold
// base still for the first clock after it.
`default_nettype none
module eaga_rows (
  input  wire        clk,
  input  wire        reset_n,
  input  wire        show,       // 0: no rows, so nothing is read
  input  wire [27:0] base,
  input  wire [23:0] sbase,
  input  wire [11:0] split,
  input  wire [11:0] width,      // in units of unit + 1 bytes
  input  wire [1:0]  unit,
  input  wire        step_own,
  input  wire [15:0] step_in,
  input  wire        twice,      // each row two times (Apollo's 640x200)
  output reg  [27:0] ln_addr,
  output reg  [12:0] ln_bytes,
  output reg         ln_valid,
  input  wire        ln_next
);
  reg         more = 1'b0;       // the row's bytes are still to be added
  reg  [11:0] left;              // rows before the split
  reg         again = 1'b0;      // twice: the row in ln_addr has been taken once
  reg         zero;              // ln_addr is 0: an address is added, not a step
  reg         at_split;          // left is 0 (a clock late: a row is always held longer)
  wire [27:0] add = !zero    ? (more ? {15'd0, ln_bytes} : {{12{step_in[15] && !step_own}}, step_in}) :
                    at_split ? {4'hF, sbase} : base;

  always @(posedge clk) begin
    ln_bytes <= (unit[0] && unit[1] ? {width[10:0], 2'b00} : unit[0] ? {width, 1'b0} : {1'b0, width}) +
                (unit == 2'd2 ? {width, 1'b0} : 13'd0);
  end

  // The split's address goes the way of the first one: 0, then added.
  wire        to_split = !ln_valid && !zero && at_split;
  wire        half     = !ln_valid && !zero && !more && !step_own;
  wire        clear    = !reset_n || to_split;
  wire        done     = ln_valid && ln_next && !(twice && !again);
  always @(posedge clk) begin
    if (!reset_n)                 again <= 1'b0;
    else if (ln_valid && ln_next) again <= twice && !again;
    at_split <= left == 12'd0;
    if (clear)          ln_addr <= 28'd0;
    else if (!ln_valid) ln_addr <= ln_addr + add;
    if (clear)          zero <= 1'b1;
    else if (!ln_valid) zero <= 1'b0;
    more     <= half && !clear;
    if (!reset_n)                             left <= split;
    else if (!ln_valid && !to_split && !half) left <= left - 12'd1;
    ln_valid <= reset_n && show && !to_split && !half && !done;
  end
endmodule
`default_nettype wire
