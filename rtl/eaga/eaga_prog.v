// EAGA: the registers of programs written for Apollo's SAGA, and who is shown:
// the chipset, the RTG driver's screen or a program's picture (plan/complete/eaga.md
// sections 1 and 2, S05).  The driver's own registers are in eaga_regs.v.
//
//   $DFF1EC L  the picture's address, taken with its low word
//   $DFF1E6 W  bytes to skip after a row
//   $DFF1F4 W  mode: size, format.  Not in Apollo's list: counts as 0
//   $DFF1D0/2  the pointer's place, for rtg_sprite
//   $DFE1C0-1FE read: the last value written; $DFE1EC and $DFE1F4 show the driver's
//              screen while it is on and no program has changed them
//   $DFF204 L  read: the raster's line, bits 19-8
//
// The CPU's words come from honig_port (p_*), the Copper's from eaga_tap (t_*, CLK_28,
// in step with clk); they are taken in turn.
//
// The driver takes the screen when it writes ON = 1 or, while ON is 1, the low
// word of its start address: then the mode is 0 and the program's address counts no more.
// So does a mode without a format (0, or an unlisted one).  Its screen switched on in
// Minimig's register (NOCRTC, on the chipset's raster) counts as ON = 1.
// A program that ends by writing back the address it had read has the driver's screen shown
// again: a picture at the driver's own address is the driver's, with its split line.
`default_nettype none
module eaga_prog (
  input  wire        clk,          // CLK_114
  input  wire        reset_n,      // as eaga_raster's, whose ON stays over the CPU's RESET instruction
  input  wire        prog_n,       // 0: the program's mode and address go: that reset, or the chipset's
  input  wire        p_we,         // one clock a word
  input  wire [5:1]  p_a,
  input  wire [15:0] p_d,
  input  wire [6:1]  p_ra,         // read address: bit 6 1: $DFE1C0 + 5:1, 0: $DFF204/6
  input  wire        p_hold,       // a read is under way: both words are of one line
  output reg  [15:0] q,            // a clock after p_ra
  input  wire        t_tgl,
  input  wire [5:1]  t_a,
  input  wire [15:0] t_d,
  // the driver's window, $B80100 (as eaga_regs), and its screen
  input  wire        we,
  input  wire [7:1]  a,
  input  wire [15:0] d,
  input  wire [23:1] start,
  input  wire        clut, f16, fmt32,
  input  wire        ena_mm,       // its screen is on without ON (NOCRTC)
  // eaga_raster
  input  wire [4:0]  cur,          // the size shown
  input  wire [11:0] line,
  // eaga_pixel, about addr
  input  wire        in_board, in_card,
  // to the raster and the pixel path
  output reg  [31:0] addr,         // the program's address
  output wire        use_addr,     // 1: it is the picture's; 0: the driver's is
  output wire [4:0]  size,         // Apollo's size, 0: the driver's raster or the chipset
  output wire [2:0]  fmt,          // Apollo's size on: the format, 0 black.  Else 0: the driver's
  output reg  [15:0] modulo,
  output wire        moving,       // one of these changed in the last four clocks: no picture may begin with them
  // the CPU's data cache (S04)
  output wire        scr,          // a mode or the driver's screen is on, as written
  output wire        hold,         // ... and names a picture outside the card, or half of an address is written
  // rtg_sprite: the pointer's place, 12 bits with sign; bit 13: outside of these, hidden (drivers write 16383)
  output wire        ptr_we,
  output wire        ptr_y,
  output wire [13:0] ptr_d
);
  localparam [5:1] PTR = 5'h08, MOD = 5'h13, AH = 5'h16, AL = 5'h17, MODE = 5'h1A;   // ($1C0 + 2 x this)
  localparam [2:0] BLACK = 3'd7;   // a listed format that is not built

  // ---- the two writers.  The Copper waits for the CPU; in a clock with the driver's writes the driver is the later one
  reg         t_seen = 1'b0;
  wire        t_we = t_tgl != t_seen && !p_we;
  wire        w_we = p_we || t_we;
  wire [5:1]  w_a  = p_we ? p_a : t_a;
  wire [15:0] w_d  = p_we ? p_d : t_d;
  always @(posedge clk) if (t_we) t_seen <= t_tgl;

  reg  [15:0] last [0:31];
  integer i;
  initial for (i = 0; i < 32; i = i + 1) last[i] = 16'd0;
  always @(posedge clk) if (w_we) last[w_a] <= w_d;

  // ---- the driver
  reg         drv_on = 1'b0, mm = 1'b0, mm_d = 1'b0;
  wire        on   = drv_on || mm;
  wire        take = (we && ((a == 7'h01 && on) || (a == 7'h3C && d[0]))) || (mm && !mm_d);
  always @(posedge clk) begin
    {mm_d, mm} <= {mm, ena_mm};
    if (!reset_n)                drv_on <= 1'b0;
    else if (we && a == 7'h3C)   drv_on <= d[0];
  end

  // ---- the program
  wire        w_mode  = w_we && w_a == MODE;
  wire        size_ok = w_d[15:13] == 3'd0 && w_d[12:8] <= 5'd21;
  wire        fmt_ok  = w_d[7:4] == 4'd0 && w_d[3:0] != 4'd0 && w_d[3:0] != 4'd7 && (w_d[3:2] != 2'b11 || w_d[3:0] == 4'hE);
  wire        ok      = size_ok && fmt_ok;
  wire        black   = w_d[3] || (w_d[12:8] == 5'd17 && w_d[2:1] == 2'b10);     // Atari, $0E, 1080p in 24 and 32 bit
  reg  [15:0] ah;
  reg  [4:0]  m_size;
  reg  [2:0]  m_fmt;
  reg         written;             // the mode, since the driver took the screen
  reg         own;                 // the address, since the driver took the screen
  reg         half = 1'b0;         // its high word is here, the low word is not
  always @(posedge clk) begin
    if (w_we && w_a == AH)  ah     <= w_d;
    if (w_we && w_a == AL)  addr   <= {ah, w_d};
    if (w_we && w_a == MOD) modulo <= w_d;
    if (!prog_n || take || (w_mode && !ok)) begin
      m_size <= 5'd0;
      m_fmt  <= 3'd0;
      own    <= 1'b0;
    end else begin
      if (w_mode) begin
        m_size <= w_d[12:8];
        m_fmt  <= black ? BLACK : w_d[2:0];
      end
      if (w_we && w_a == AL) own <= 1'b1;
    end
    if (!prog_n || take || (w_we && w_a == AL) || (w_mode && !ok)) half <= 1'b0;
    else if (w_we && w_a == AH) half <= 1'b1;
    if (!prog_n || take) written <= 1'b0;
    else if (w_mode)      written <= 1'b1;
  end

  // (a write shows in addr a clock later, in what in_board and in_card say of it two, in the latches behind three)
  reg  [3:0]  sh = 4'd0;
  always @(posedge clk) sh <= {sh[2:0], take || (w_we && (w_a == AL || w_a == MOD || w_a == MODE))};
  assign moving = |sh;

  // ---- who is shown.  Its own address counts, or, over the driver's screen, that one's until it has written one
  reg         board_r, card_r;     // about the address a clock ago
  reg         same;                // it is the driver's
  always @(posedge clk) {board_r, card_r, same} <= {in_board, in_card, addr == {8'h40, start, 1'b0}};
  wire        wrote  = own || !on;
  wire        mine   = wrote && !(on && same);
  wire        can    = board_r || card_r || !mine;
  assign size        = can ? m_size : 5'd0;
  // While the raster is not yet the one asked for: black in Apollo's sizes, the driver's own picture in its
  wire        now    = size == cur;
  assign fmt         = can && now ? m_fmt : 3'd0;
  assign use_addr    = mine && now && (board_r || card_r);
  assign scr         = on || m_size != 5'd0;
  // (the cache pushes for the high word, and for a low word of 0 it does not: held from the one to the other, wherever it leads)
  assign hold        = scr && (half || (mine && board_r));

  // ---- reads
  reg  [11:0] line_q;
  wire [2:0]  drv_fmt = !on ? 3'd0 : clut ? 3'd1 : fmt32 ? 3'd5 : f16 ? 3'd2 : 3'd3;
  always @(posedge clk) begin
    if (!p_hold) line_q <= line;
    if (!p_ra[6])
      q <= p_ra[1] ? {line_q[7:0], 8'd0} : {12'd0, line_q[11:8]};
    else if (p_ra[5:1] == MODE && (!written || (on && m_fmt == 3'd0)))
      q <= {13'd0, drv_fmt};
    else if (p_ra[5:2] == AH[5:2] && !wrote)
      q <= p_ra[1] ? {start[15:1], 1'b0} : {8'h40, start[23:16]};
    else
      q <= last[p_ra[5:1]];
  end

  assign ptr_we = w_we && w_a[5:2] == PTR[5:2];
  assign ptr_y  = w_a[1];
  assign ptr_d  = {w_d[15:11] != 5'd0 && w_d[15:11] != 5'h1F, w_d[12:0]};
endmodule
`default_nettype wire
