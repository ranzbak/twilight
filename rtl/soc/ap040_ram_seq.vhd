--------------------------------------------------------------------------
-- ap040_ram_seq.vhd - Stage E2 Task 4.
--
-- One AP68040 memory access in, a sequence of UNIT PORT accesses out.
--
-- The unit port contract (E2 decision D3): one request is at most two
-- CONSECUTIVE words inside ONE 16-byte line, with a byte select per byte.
--   u_wadr  word address of word A
--   u_bs    {A hi, A lo, A+2 hi, A+2 lo}, active high
--   u_wdat  {word A, word A+2};  u_rdat the same, valid with u_ack
-- "hi" is the even byte address (big endian), matching the nuds/nlds lanes
-- the 16-bit adapter this replaces drove.
--
-- The operand covers up to five byte lanes from the word at addr on.  A unit
-- has four lanes, or two when that word is the last one of its line; what is
-- left is a second unit, and there is never a third: a longword at an odd
-- offset is bytes 1..3 as bs=0111, then byte 4.  The second unit starts four
-- lanes on, or two: so its data are the first unit's as they stand, or with
-- the words exchanged, and one register with the operand rotated into its
-- lanes serves both (F02; sim/ram_seq/proof.sh: the same as the version that
-- walked the operand byte by byte).  Lanes that u_bs does not select carry
-- anything.
--
-- Data alignment follows the core, not the bus: wdata and rdata are
-- RIGHT-aligned by size (byte in [7:0], word in [15:0], long in [31:0]),
-- while operand bytes travel MSB first, exactly as ap040_bus16_adapter.v
-- shifted them.
--
-- ack is a LEVEL, held until req drops -- not a pulse.  This block runs on
-- the memory clock and the master that reads ack runs on clk_38, so the D4
-- crossing contract applies; a held level is stable across the whole capture
-- window and needs no edge shaping.
--------------------------------------------------------------------------

LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE ieee.numeric_std.ALL;

ENTITY ap040_ram_seq IS
	GENERIC (
		-- Width of addr in bits (26 = 64 MB, the SDRAM; the DDR3 board's
		-- instance sets its own, TG68K.vhd ddr_aw).
		aw : integer := 26;
		-- Test hook, 0 in every build.  1 drops the 16-byte line limit, so
		-- units are allowed to cross a line: sim/ram_seq's mutant mode sets
		-- it and MUST fail.  A sweep that reports no failures either way is
		-- a sweep with no teeth.
		line_mutant : integer := 0;
		-- 1: a line read (line = '1') is ONE request on the line port (l_*),
		-- whose whole 16-byte line comes back at once; the four long words go
		-- to the master as four done beats, critical word first and wrapping,
		-- advanced by take (findings/rtg-review/cpu-path.md, line bursts).
		-- 0: line is ignored, a line read is its first long word, as before.
		line_burst : integer := 0;
		-- 1: a write is answered as soon as it is latched; wpend is high until
		-- its last unit has been acknowledged.  Whoever reads memory behind
		-- the CPU's back, and a reset, must wait for that (H02).
		post : integer := 0;
		-- 1: a line read is answered a long word a clock, straight from the unit
		-- port's data register, and with blk it is 64 bytes in one request.
		-- take and l_rdat are then not used, l_ack is a pulse for each 16 bytes
		-- (needs line_burst = 1; ddr3_fastram LINE64).
		line64 : integer := 0
	);
	PORT (
		clk      : IN  std_logic;                        -- memory clock
		reset    : IN  std_logic;                        -- active low
		-- the access, held stable while req is high
		req      : IN  std_logic;
		we       : IN  std_logic;
		ir       : IN  std_logic;
		size     : IN  std_logic_vector(1 downto 0);     -- 0 B, 1 W, 2 L
		addr     : IN  std_logic_vector(aw-1 downto 0);    -- MAPPED byte address
		wdata    : IN  std_logic_vector(31 downto 0);    -- right-aligned
		ack      : OUT std_logic;                        -- level, until req drops
		wpend    : OUT std_logic;                        -- post: an answered write is still here
		rdata    : OUT std_logic_vector(31 downto 0);    -- right-aligned
		-- D3 placement gate: a unit may only be LAUNCHED while this is high,
		-- so every unit of a split access lands on the grid, not just the first
		gate     : IN  std_logic;
		-- ... EXCEPT a unit the controller can answer from its line buffer,
		-- which takes no SDRAM slot and cannot disturb the chipset's accesses.
		-- Valid one clock after the fields go out, which is exactly when
		-- RS_LAUNCH first looks at it (Stage E2 Task 5b).  The D3 rule is about
		-- where chip-RAM WRITE acknowledges land, and a write is never a hit.
		hit      : IN  std_logic := '0';
		-- the unit port
		u_req    : OUT std_logic;
		u_we     : OUT std_logic;
		u_ir     : OUT std_logic;
		u_wadr   : OUT std_logic_vector(aw-1 downto 1);
		u_bs     : OUT std_logic_vector(3 downto 0);
		u_wdat   : OUT std_logic_vector(31 downto 0);
		u_rdat   : IN  std_logic_vector(31 downto 0);
		u_ack    : IN  std_logic;
		-- line bursts (line_burst = 1).  line: this read is a line fill and
		-- may be answered as a burst (with req; ignored for writes).  burst:
		-- the done level is a beat of a burst, three more follow.  take: the
		-- master consumed the done level (one clk pulse), so the next beat
		-- goes out.  The line port: l_req a level until l_ack (a level, held
		-- until l_req drops) with the line address on u_wadr; l_rdat the
		-- line, word k at [16k+15:16k], valid from l_ack until the next line
		-- or unit read (the backend holds it).
		line     : IN  std_logic := '0';
		blk      : IN  std_logic_vector(3 downto 0) := "0000"; -- line64, with line: /= 0 is the whole 64 bytes, from the 16 at addr on, upwards and round
		take     : IN  std_logic := '0';
		burst    : OUT std_logic;
		l_req    : OUT std_logic;
		l_ack    : IN  std_logic := '0';
		l_rdat   : IN  std_logic_vector(127 downto 0) := (OTHERS => '0');
		-- ddr3_fastram LINEW, never with req: a long word of a line that goes out
		-- is on addr and wdata (a pulse; one may come every clock).  It stands on
		-- u_wadr, u_bs and u_wdat a clock later, with u_lw.  Only while idle is high
		lw       : IN  std_logic := '0';
		u_lw     : OUT std_logic;
		idle     : OUT std_logic
	);
END ap040_ram_seq;

ARCHITECTURE rtl OF ap040_ram_seq IS

	TYPE state_t IS (RS_IDLE, RS_LAUNCH, RS_WAIT, RS_GAP, RS_DONE, RS_LREQ, RS_LBEAT);
	SIGNAL nblk   : unsigned(1 downto 0);       -- line64: blocks of 16 bytes behind this one
	SIGNAL v1     : std_logic;                  -- line64: the unit port's data register gets a long word at this edge's end
	SIGNAL st     : state_t;

	SIGNAL odd    : std_logic;                  -- the operand starts in lane 1
	SIGNAL last   : std_logic;                  -- the first unit has the last word of its line
	SIGNAL second : std_logic;                  -- this is the second unit
	SIGNAL more   : std_logic_vector(3 downto 1);  -- u_bs(3 downto 1) of the second unit, 0: there is none
	SIGNAL rbuf   : std_logic_vector(31 downto 0) := (OTHERS => '0');  -- read operand, in the first unit's lanes
	SIGNAL sz_r   : std_logic_vector(1 downto 0) := "00";
	SIGNAL done_r : std_logic;
	SIGNAL wpend_r : std_logic;
	SIGNAL armed  : std_logic;                  -- this unit's fields are out
	SIGNAL l_req_r : std_logic;
	SIGNAL lw_r   : std_logic := '0';
	SIGNAL bidx   : unsigned(1 downto 0);       -- line burst: A3:A2 of the beat out
	SIGNAL bcnt   : unsigned(1 downto 0);       -- line burst: beats taken

	SIGNAL u_req_r  : std_logic;
	SIGNAL u_we_r   : std_logic;
	SIGNAL u_ir_r   : std_logic;
	SIGNAL u_wadr_r : std_logic_vector(aw-1 downto 1) := (OTHERS => '0');
	SIGNAL u_bs_r   : std_logic_vector(3 downto 0);
	SIGNAL u_wdat_r : std_logic_vector(31 downto 0) := (OTHERS => '0');

	SIGNAL load   : std_logic;                  -- an access, or lw: its fields go out at this edge
	SIGNAL next_u : std_logic;                  -- the second unit's do

	-- long word n (A3:A2) of a line as the line port carries it
	FUNCTION lword(l : std_logic_vector(127 downto 0);
	               n : unsigned(1 downto 0)) RETURN std_logic_vector IS
		VARIABLE k : integer RANGE 0 TO 3;
	BEGIN
		k := to_integer(n);
		RETURN l(32*k + 15 downto 32*k) & l(32*k + 31 downto 32*k + 16);
	END FUNCTION;

	-- the operand rotated into its lanes; what its size does not have, anything
	FUNCTION lanes(d : std_logic_vector(31 downto 0); s : std_logic_vector(1 downto 0);
	               o : std_logic) RETURN std_logic_vector IS
		VARIABLE w : std_logic_vector(31 downto 0);
	BEGIN
		w := d;
		IF s(1) = '0' THEN w(31 downto 16) := d(15 downto 0); END IF;
		IF s = "00" THEN w(31 downto 24) := d(7 downto 0); END IF;
		IF o = '1' THEN w := w(7 downto 0) & w(31 downto 8); END IF;
		RETURN w;
	END FUNCTION;

BEGIN

	load   <= '1' WHEN st = RS_IDLE AND ((req = '1' AND done_r = '0') OR lw = '1') ELSE '0';   -- (lw: only the fields count)
	next_u <= '1' WHEN st = RS_LAUNCH AND armed = '0' ELSE '0';

	-- address and data: they need no reset
	PROCESS(clk)
		VARIABLE step : unsigned(1 downto 0);
	BEGIN
		IF rising_edge(clk) THEN
			IF load = '1' THEN
				u_wadr_r <= addr(aw-1 downto 1);
				u_wdat_r <= lanes(wdata, size, addr(0));
				sz_r     <= size;
				odd      <= addr(0);
			ELSIF next_u = '1' THEN
				-- two words on, or one: the next line
				IF last = '1' THEN step := "01"; ELSE step := "10"; END IF;   -- (VHDL-93: Vivado reads this file so)
				u_wadr_r <= std_logic_vector(unsigned(u_wadr_r) + step);
				IF last = '1' THEN u_wdat_r <= u_wdat_r(15 downto 0) & u_wdat_r(31 downto 16); END IF;
			ELSIF line64 /= 0 AND st = RS_LREQ AND (l_ack = '1' OR bcnt /= 0) THEN
				u_wadr_r(3 downto 2) <= std_logic_vector(unsigned(u_wadr_r(3 downto 2)) + 1);
			END IF;

			-- what comes back, into the lanes of the first unit.  A long word
			-- of a line is taken at every clock, valid or not: only done_r
			-- knows (line64).
			IF (st = RS_WAIT AND u_ack = '1') OR (line64 /= 0 AND (st = RS_LREQ OR st = RS_LBEAT)) THEN
				IF second = '0' THEN
					rbuf <= u_rdat;
				ELSIF last = '0' THEN
					rbuf(31 downto 24) <= u_rdat(31 downto 24);
				ELSE
					rbuf(15 downto 0) <= u_rdat(31 downto 16);
					IF odd = '1' THEN rbuf(31 downto 24) <= u_rdat(15 downto 8); END IF;
				END IF;
			ELSIF line64 = 0 AND line_burst /= 0 AND st = RS_LREQ THEN
				rbuf <= lword(l_rdat, bidx);
			ELSIF line64 = 0 AND line_burst /= 0 AND st = RS_LBEAT AND take = '1' THEN
				rbuf <= lword(l_rdat, bidx + 1);
			END IF;
		END IF;
	END PROCESS;

	PROCESS(clk, reset)
		VARIABLE m    : std_logic_vector(0 to 4);      -- the lanes that the operand covers
	BEGIN
		IF reset = '0' THEN
			st       <= RS_IDLE;
			last     <= '0';
			second   <= '0';
			more     <= (OTHERS => '0');
			done_r   <= '0';
			wpend_r  <= '0';
			armed    <= '0';
			l_req_r  <= '0';
			bidx     <= (OTHERS => '0');
			bcnt     <= (OTHERS => '0');
			nblk     <= (OTHERS => '0');
			v1       <= '0';
			u_req_r  <= '0';
			u_we_r   <= '0';
			u_ir_r   <= '0';
			u_bs_r   <= (OTHERS => '0');
		ELSIF rising_edge(clk) THEN
			-- the completion level lasts exactly as long as the request does
			-- (a burst's beats ride over the router's q_req masks: take ends it)
			IF req = '0' AND st /= RS_LBEAT THEN
				done_r <= '0';
			END IF;
			lw_r <= lw;

			CASE st IS

				WHEN RS_IDLE =>
					u_req_r <= '0';
					IF load = '1' THEN
						nblk   <= (OTHERS => blk(0));
						v1     <= '0';
						u_we_r <= we;
						u_ir_r <= ir;
						-- the first unit's fields, so RS_LAUNCH only waits for
						-- the gate
						m(0) := NOT addr(0);
						m(1) := addr(0) OR size(0) OR size(1);
						m(2) := size(1) OR (size(0) AND addr(0));
						m(3) := size(1);
						m(4) := size(1) AND addr(0);
						second <= '0';
						last   <= '0';
						u_bs_r <= m(0 to 3);
						more   <= m(4) & "00";
						IF line_mutant = 0 AND addr(3 downto 1) = "111" THEN
							last   <= '1';
							u_bs_r <= m(0 to 1) & "00";
							more   <= m(2 to 4);
						END IF;
						armed  <= '1';
						IF lw = '0' THEN st <= RS_LAUNCH; END IF;
						IF post /= 0 AND we = '1' AND lw = '0' THEN
							done_r  <= '1';
							wpend_r <= '1';
						END IF;
						IF line_burst /= 0 AND line = '1' AND we = '0' THEN
							-- the line port instead of the unit port (no gate: the
							-- DDR3 sequencer runs ungated, ddr_gate_free)
							bidx    <= unsigned(addr(3 downto 2));
							bcnt    <= (OTHERS => '0');
							l_req_r <= '1';
							st      <= RS_LREQ;
						END IF;
					END IF;

				WHEN RS_LREQ =>
					IF line64 /= 0 THEN
						-- l_ack: the controller shows 16 bytes, for four clocks.  The
						-- front end's register loads the long word at u_wadr at every
						-- clock, rbuf a clock behind it; so the answer moves only the
						-- address, a counter and v1, and no data waits for it.
						done_r <= v1;
						v1     <= '0';
						IF l_ack = '1' THEN
							l_req_r <= '0';
						END IF;
						IF l_ack = '1' OR bcnt /= 0 THEN
							v1   <= '1';
							bcnt <= bcnt + 1;
							IF bcnt = 3 THEN
								nblk <= nblk - 1;
								IF nblk = 0 THEN st <= RS_LBEAT; END IF;
							END IF;
						END IF;
					ELSIF l_ack = '1' THEN
						l_req_r <= '0';
						done_r  <= '1';
						st      <= RS_LBEAT;
					END IF;

				WHEN RS_LBEAT =>
					IF line64 /= 0 THEN
						-- the last two long words, and until the request is gone
						done_r <= v1;
						v1     <= '0';
						IF req = '0' AND v1 = '0' AND done_r = '0' THEN
							st <= RS_IDLE;
						END IF;
					-- done_r stays up: the router answers one beat per kernel
					-- edge, and take moves rbuf on before the next one samples it
					ELSIF take = '1' THEN
						IF bcnt = 3 THEN
							done_r <= '0';
							st     <= RS_IDLE;
						ELSE
							bidx <= bidx + 1;
						END IF;
						bcnt <= bcnt + 1;
					END IF;

				WHEN RS_LAUNCH =>
					-- The unit's fields go out on the first edge here and the
					-- request only on a later one, when the placement gate is
					-- open: cpu_cache_new registers the live address and acts
					-- in the request's first cycle, so it needs the fields a
					-- cycle early, as the old port had the address a cycle
					-- before the select.  Every unit is gated, not just the
					-- first.
					IF next_u = '1' THEN
						second <= '1';
						u_bs_r <= more & '0';
						more   <= (OTHERS => '0');
					END IF;
					armed    <= '1';
					IF (gate = '1' OR hit = '1') AND armed = '1' THEN
						u_req_r  <= '1';
						st       <= RS_WAIT;
					END IF;

				WHEN RS_WAIT =>
					IF u_ack = '1' THEN
						u_req_r <= '0';
						armed   <= '0';
						-- The LAST unit finishes here, on the acknowledge edge:
						-- RS_GAP only exists to drop the request before the
						-- NEXT unit, and RS_DONE only to raise done_r, which
						-- this edge can do (Stage E2 Task 5a, -2 clk per
						-- access; with the 1:3 quantisation that is often a
						-- whole clk_38 period).
						IF more = "000" THEN
							IF post = 0 OR u_we_r = '0' THEN
								done_r <= '1';
							END IF;
							wpend_r <= '0';
							st     <= RS_IDLE;
						ELSE
							st     <= RS_GAP;
						END IF;
					END IF;

				WHEN RS_GAP =>
					-- One cycle with the request low, between the units of a
					-- split access.  Both RAM controllers hold their
					-- acknowledge until the request drops, so a new address
					-- presented on the ack edge would be lost.  (The last unit
					-- does not come through here; see RS_WAIT.)
					st <= RS_LAUNCH;

				WHEN RS_DONE =>
					-- unreachable since Task 5a; kept so the state encoding and
					-- the bench's state names do not change
					done_r <= '1';
					st     <= RS_IDLE;

			END CASE;
		END IF;
	END PROCESS;

	u_req  <= u_req_r;
	l_req  <= l_req_r;
	u_lw   <= lw_r;
	idle   <= '1' WHEN st = RS_IDLE ELSE '0';
	burst  <= '1' WHEN st = RS_LBEAT OR (line64 /= 0 AND st = RS_LREQ) ELSE '0';
	u_we   <= u_we_r;
	u_ir   <= u_ir_r;
	u_wadr <= u_wadr_r;
	u_bs   <= u_bs_r;
	u_wdat <= u_wdat_r;

	ack   <= done_r;
	wpend <= wpend_r;

	-- right-align the read operand for the core
	PROCESS(rbuf, sz_r, odd)
		VARIABLE w : std_logic_vector(31 downto 0);
	BEGIN
		w := rbuf;
		IF odd = '1' THEN w := rbuf(23 downto 0) & rbuf(31 downto 24); END IF;
		CASE sz_r IS
			WHEN "00"   => rdata <= x"000000" & w(31 downto 24);
			WHEN "01"   => rdata <= x"0000" & w(31 downto 16);
			WHEN OTHERS => rdata <= w;
		END CASE;
	END PROCESS;

END rtl;
