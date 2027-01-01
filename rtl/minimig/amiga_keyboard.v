module amiga_keyboard #(parameter CHIPSET_LUTRAM = 0)   // 1: the table of the keys that are down in LUT RAM
(
  input        clk,               // clock
  input        clk7_en,
  input        clk7n_en,
  input        reset,             // reset
  output       kbdrst,            // keyboard reset out
  input        kbddat_i,          // ps2 keyboard data
  input        kbdclk_i,          // ps2 keyboard clock
  output       kbddat_o,          // ps2 keyboard data
  output       kbdclk_o,          // ps2 keyboard clock
  input        keyboard_disabled, // disable keystrokes
  input        kbd_mouse_strobe,
  input        kms_level,
  input  [1:0] kbd_mouse_type,
  input  [7:0] kbd_mouse_data,
  output [7:0] osd_ctrl,          // osd control
  output       _lmb,
  output       _rmb,
  output [5:0] _joy2,
  output       aflock,            // auto fire lock
  output       freeze,            // Action Replay freeze key
  input        _f_led,            // audio filter LED
  input        disk_led,          // floppy disk activity LED
  output [5:0] mou_emu,
  output [5:0] joy_emu,
  input        hrtmon_en,

  output reg   key_strobe,        // parallel data out
  output reg [7:0] key_data,
  input        keyack,

  output reg   kbclk,             // serial data out
  output reg   kbdata
);

wire        keystrobe;
wire  [7:0] keydat;
reg   [7:0] osd_ctrl_reg;
assign osd_ctrl = osd_ctrl_reg;

// serial transmitter
always @(posedge clk) begin
    reg [10:0] txcnt;
    reg  [7:0] txsr;

    if (reset) begin
        kbclk <= 1;
        kbdata <= 1;
    end else if (clk7_en) begin
        // initialize the transmitter when key_strobe detected
        if (key_strobe) begin
            txcnt <= { 3'h7, 8'hff };
            txsr <= key_data;
        end

        // first put the data bit on kbdata
        if (txcnt[7:0] == 8'hff) begin
            kbdata <= txsr[7];
            txsr <= { txsr[6:0], 1'b0 };
        end
        // then a clock pulse follows
        if (txcnt[7:0] == 8'hc0) kbclk <= 0;
        if (txcnt[7:0] == 8'h40) kbclk <= 1;

        if (|txcnt) txcnt <= txcnt - 1'd1;
    end
end

`ifdef MINIMIG_PS2_KEYBOARD

wire freeze_out;
wire keystrobe_ps2;
wire [7:0] osd_ctrl_ps2;
wire osd_ctrl_strobe_ps2;

ciaa_ps2keyboard  kbd1
(
  .clk(clk),
  .clk7_en(clk7_en),
  .reset(reset),
  .ps2kdat_i(kbddat_i),
  .ps2kclk_i(kbdclk_i),
  .ps2kdat_o(kbddat_o),
  .ps2kclk_o(kbdclk_o),
  .leda(~_f_led),     // keyboard joystick LED - num lock
  .ledb(disk_led),    // disk activity LED - scroll lock
  .aflock(aflock),
  .kbdrst(kbdrst),
  .keydat(keydat[7:0]),
  .keystrobe(keystrobe_ps2),
  .keyack(keyack),
  .keyboard_disabled(keyboard_disabled),
  .osd_ctrl(osd_ctrl_ps2),
  .osd_strobe(osd_ctrl_strobe_ps2),
  ._lmb(),                  // keyboard mouse emulation removed (Paul,
  ._rmb(),                  // 2026-09-24): "not very useful, I have a mouse"
  ._joy2(_joy2),
  .freeze(freeze_out),
  .mou_emu(mou_emu),        // no longer used: userio ties it off
  .joy_emu(joy_emu)
);

assign _lmb = 1'b1;
assign _rmb = 1'b1;

// Which key events reach the Amiga while the OSD has the keyboard: see
// kbd_release_gate below.  A key the Amiga saw go down always gets its
// release, so opening the OSD while a key is held cannot leave it stuck.
wire pass_ps2;
wire pass_kms;
wire [127:0] keys_down;
wire       fz_inject;           // freeze_release: send the release of fz_idx
wire [6:0] fz_idx;
wire       fz_clr;              // the Amiga read it: clear fz_idx in the table

kbd_release_gate #(.CHIPSET_LUTRAM(CHIPSET_LUTRAM)) gate_ps2
(
  .clk(clk), .clk7_en(clk7_en), .reset(reset),
  .disabled(keyboard_disabled),
  .strobe_a(keystrobe_ps2), .code_a(keydat),
  .strobe_b(kbd_mouse_strobe & ~keystrobe_ps2), .code_b(kbd_mouse_data),
  .pass_a(pass_ps2), .pass_b(pass_kms),
  .clr(fz_clr), .clr_idx(fz_idx), .down_o(keys_down)
);

// The HRTmon freeze goes out only after the Amiga has the release of every
// key it holds (freeze_release below): the freeze key is Ctrl+Break, and a
// Ctrl let go inside HRTmon went to HRTmon, so AmigaOS kept it pressed.
freeze_release fz
(
  .clk(clk), .clk7_en(clk7_en), .reset(reset),
  .freeze_key(hrtmon_en && freeze_out),
  .down(keys_down),
  .busy(pass_ps2 || pass_kms),
  .keyack(keyack),
  .inject(fz_inject), .idx(fz_idx), .clr(fz_clr),
  .fire(freeze)
);

`ifdef MINIMIG_EXTRA_KEYBOARD

reg keystrobe_reg;
assign keystrobe = keystrobe_reg | keystrobe_ps2;

// !!! Amiga receives keycode ONE STEP ROTATED TO THE RIGHT AND INVERTED !!!
always @(posedge clk) begin

    if(osd_ctrl_strobe_ps2)
        osd_ctrl_reg<=osd_ctrl_ps2;
    else if (kbd_mouse_strobe)
        osd_ctrl_reg<=kbd_mouse_data;

    if (reset) begin
        key_data <= 8'h00;
        key_strobe <= 0;
    end else if (clk7_en) begin
        keystrobe_reg<=1'b0;
        if (pass_ps2) begin
            key_data <= ~{keydat[6:0],keydat[7]};
            key_strobe <= 1;
        end else if (pass_kms) begin
            keystrobe_reg<=1'b1;
            key_data <= ~{kbd_mouse_data[6:0],kbd_mouse_data[7]};
            key_strobe <= 1;
        end else if (fz_inject) begin
            key_data <= ~{fz_idx,1'b1};   // the release of fz_idx
            key_strobe <= 1;
        end else begin
            key_strobe <= 0;
        end
    end
end

`else

assign keystrobe=keystrobe_ps2;

// sdr register
// !!! Amiga receives keycode ONE STEP ROTATED TO THE RIGHT AND INVERTED !!!
always @(posedge clk) begin
    osd_ctrl_reg<=osd_ctrl_ps2;
    if (reset) begin
        key_data <= 8'h00;
        key_strobe <= 0;
    end else if (clk7_en) begin
        if (pass_ps2) begin
            key_strobe <= 1;
            key_data <= ~{keydat[6:0],keydat[7]};
        end else if (fz_inject) begin
            key_strobe <= 1;
            key_data <= ~{fz_idx,1'b1};   // the release of fz_idx
        end else begin
            key_strobe <= 0;
        end
    end
end
`endif
  
`else
//MiST kbd

assign kbdrst = 1'b0;
assign _lmb = 1'b1;
assign _rmb = 1'b1;
assign _joy2 = 6'b11_1111;
assign joy_emu = 6'b11_1111;
assign mou_emu = 6'b11_1111;
reg freeze_reg=0;
assign freeze = freeze_reg;
assign aflock = 1'b0;

reg keystrobe_reg;
assign keystrobe = keystrobe_reg && ((kbd_mouse_type == 2) || (kbd_mouse_type == 3));


reg kms_levelD;
always @(posedge clk) begin
    if (clk7n_en) begin
        keystrobe_reg <= 0;
        kms_levelD <= kms_level;
        if (kms_level ^ kms_levelD) keystrobe_reg <= 1;
    end
end

// !!! Amiga receives keycode ONE STEP ROTATED TO THE RIGHT AND INVERTED !!!
always @(posedge clk) begin
    if (reset) begin
        key_strobe <= 0;
        key_data <= 0;
        osd_ctrl_reg <= 0;
    end else if (clk7_en) begin
        key_strobe <= 0;
        if (keystrobe && (kbd_mouse_type == 2) && ~keyboard_disabled) begin
            key_strobe <= 1;
            key_data <= ~{kbd_mouse_data[6:0],kbd_mouse_data[7]};
            if (hrtmon_en && (kbd_mouse_data == 8'h5f))
                freeze_reg <= 1;
            else
                freeze_reg <= 0;
        end
        if(keystrobe && ((kbd_mouse_type == 2) || (kbd_mouse_type == 3)))
            osd_ctrl_reg <= kbd_mouse_data;
    end
end

`endif

endmodule


// Key events and the OSD (2026-09-24).  With the OSD open the Amiga must see
// no keystrokes -- but it must see the RELEASE of a key it already saw go
// down.  Blocking both directions (the old `strobe & ~keyboard_disabled`)
// lost the release of any key held when the OSD opened, so after closing it
// the Amiga kept that key pressed: a stuck qualifier (Amiga, Alt, Shift) made
// typing impossible, and Amiga+Alt is AmigaOS's keyboard mouse button, so it
// could also look like a held right mouse button.  (The PS/2 mouse buttons are
// levels, not events, and are not gated here.)
//
// `down` holds, per Amiga key code, whether the Amiga has seen that key go
// down and not yet come up.  Rules, per event (code bit 7 = release):
//   OSD closed: everything passes, and `down` follows.
//   OSD open:   a press is blocked; a release passes only if `down` says the
//               Amiga has the key down -- so releases of keys pressed only for
//               the OSD (arrows, Enter, Esc) stay blocked too.
// Two sources share one table (the PS/2 keyboard, and keys the firmware
// injects); the caller never presents both in the same clock.
module kbd_release_gate #(parameter CHIPSET_LUTRAM = 0)
(
  input        clk,
  input        clk7_en,
  input        reset,
  input        disabled,        // the OSD has the keyboard
  input        strobe_a,
  input  [7:0] code_a,          // Amiga key code, bit 7 = release
  input        strobe_b,
  input  [7:0] code_b,
  output       pass_a,
  output       pass_b,
  input        clr,             // freeze_release: the Amiga read the release of clr_idx
  input  [6:0] clr_idx,
  output [127:0] down_o
);

reg [127:0] down = 128'd0;

// CHIPSET_LUTRAM = 1: the table is a small RAM in place of down, which nothing reads then (synthesis drops it).  A reset clears it, an entry
// a clock (sweep); until that is done it reads as empty.  Every reset is longer than that (the shortest, the CPU's RESET instruction: 512 clocks).
// Only the entry of the event and that of clr_idx are read, so each stands for the whole table.
wire         q_ev, q_clr;
wire [127:0] seen = CHIPSET_LUTRAM != 0 ? {128{q_ev}} : down;
assign down_o     = CHIPSET_LUTRAM != 0 ? {128{q_clr}} : down;

function allowed(input [7:0] code, input dis, input [127:0] dn);
  allowed = !dis || (code[7] && dn[code[6:0]]);
endfunction

assign pass_a = strobe_a && allowed(code_a, disabled, seen);
assign pass_b = strobe_b && allowed(code_b, disabled, seen);

// one indexed write (a, then b, then clr): separate writes cost a decoder each
wire       we = pass_a || pass_b || clr;
wire [6:0] wi = pass_a ? code_a[6:0] : pass_b ? code_b[6:0] : clr_idx;
wire       wv = pass_a ? !code_a[7]  : pass_b && !code_b[7];

always @(posedge clk) begin
  if (reset)
    down <= 128'd0;
  else if (clk7_en && we)
    down[wi] <= wv;
end

generate if (CHIPSET_LUTRAM != 0) begin : g_ram
  (* ram_style = "distributed" *) reg mem [0:127];
  integer i;
  initial for (i = 0; i < 128; i = i + 1) mem[i] = 1'b0;
  reg [7:0] sweep   = 8'h80;      // bit 7: done
  reg       reset_d = 1'b0;
  wire [6:0] ev = strobe_a ? code_a[6:0] : code_b[6:0];
  assign q_ev  = sweep[7] && mem[ev];
  assign q_clr = mem[clr_idx];     // (freeze_release reads it only outside a reset)
  always @(posedge clk) begin
    reset_d <= reset;
    if (reset && !reset_d) sweep <= 8'd0;
    else if (!sweep[7])    sweep <= sweep + 8'd1;
    if (!sweep[7] || (!reset && clk7_en && we))
      mem[sweep[7] ? wi : sweep[6:0]] <= sweep[7] && wv;
  end
end else begin : g_noram
  assign q_ev = 1'b0, q_clr = 1'b0;
end endgenerate

endmodule


// The HRTmon freeze and held keys (2026-12-23).  The freeze key is Ctrl+Break:
// AmigaOS sees Ctrl go down, the freeze takes the CPU into HRTmon, and the
// Ctrl release goes to HRTmon, which polls CIA-A itself.  Back in AmigaOS,
// Ctrl was still held and typing gave control codes (Paul: one Ctrl press
// cured it).  Passing the release later cannot work: there is no "HRTmon
// left" event.  So the freeze waits: on the freeze key, every key the Amiga
// has down (kbd_release_gate's table) gets its release first, each one
// strobed into CIA-A, then the freeze pulse goes out.  A bit is cleared only
// once the Amiga has read the release (keyack); a key event of the keyboard
// in between (busy) wins and the release goes out again, and after any key
// event the scan starts over before the pulse, as that key may sit below the
// scan's position (bench sim/hrtmon/kbd_freeze_tb.v T5).  Without keyack
// (keyboard interrupt off) a release counts as sent after RTO.
// A release takes about 1 ms (the keyack, then GAP for the OS handshake),
// which nobody notices in a freeze.
module freeze_release
#(
  parameter RTO = 17'd70900,    // clk7 counts: 10 ms without keyack
  parameter GAP = 17'd7090      // 1 ms after a release, before the next
)
(
  input            clk,
  input            clk7_en,
  input            reset,
  input            freeze_key,  // level: HRTmon's freeze key is down
  input  [127:0]   down,
  input            busy,        // a keyboard event takes key_strobe this cycle
  input            keyack,
  output           inject,      // strobe the release of idx (when !busy)
  output reg [6:0] idx = 7'd0,
  output           clr,
  output reg       fire = 1'b0  // one clk7 period: the freeze to cart.v
);

localparam IDLE = 2'd0, SCAN = 2'd1, ACK = 2'd2, WAIT = 2'd3;
reg [1:0]  st = IDLE;
reg        key_d = 1'b0;
reg [16:0] cnt = 17'd0;
reg        again = 1'b0;        // a key event during this pass: scan once more

assign inject = clk7_en && st == SCAN && down[idx] && !busy;
// keyack: the Amiga read it; timeout: counted as sent, so a missing keyack
// cannot block the freeze; busy (a keyboard event overwrote it): kept, sent again
assign clr    = clk7_en && st == ACK && (keyack || (cnt == RTO && !busy));

always @(posedge clk) begin
  if (reset) begin
    st <= IDLE;
    key_d <= 1'b0;
    fire <= 1'b0;
  end else if (clk7_en) begin
    key_d <= freeze_key;
    fire <= 1'b0;
    if (st != IDLE && busy)
      again <= 1'b1;            // the key may sit below idx: the scan passed it
    case (st)
      IDLE: if (freeze_key && !key_d) begin
              st <= SCAN;
              idx <= 7'd0;
              again <= 1'b0;
            end
      SCAN: if (down[idx]) begin
              if (!busy) begin
                st <= ACK;
                cnt <= 17'd0;
              end
            end else if (idx == 7'd127) begin
              if (again || busy) begin
                again <= 1'b0;
                idx <= 7'd0;
              end else begin
                fire <= 1'b1;
                st <= IDLE;
              end
            end else
              idx <= idx + 7'd1;
      ACK:  if (keyack || busy || cnt == RTO) begin
              st <= WAIT;
              cnt <= 17'd0;
            end else
              cnt <= cnt + 17'd1;
      WAIT: if (cnt == GAP)
              st <= SCAN;   // the same idx: cleared, or sent again after busy
            else
              cnt <= cnt + 17'd1;
    endcase
  end
end

endmodule
