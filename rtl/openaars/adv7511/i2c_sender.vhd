----------------------------------------------------------------------------------
-- Engineer: <mfield@concepts.co.nz
--
-- Description: Send register writes over an I2C-like interface
--
-- Changed to adv7511 init by emu.(AN-1720)
--
-- Write only: after each reset the table goes out once, each entry as START,
-- three bytes, STOP.  Acknowledges are not looked at, as before; a low SCL
-- (clock stretching) and another master on the bus are waited for.  An entry cut
-- off by a reset is sent again and the table goes on from there.
-- Bench: sim/i2c_sender/run.sh (the bytes of the sender this replaced).
----------------------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity i2c_sender is
  port(
    clk       : in  std_logic;
    rst       : in  std_logic;
    scl_i     : in  std_logic;
    scl_t     : out std_logic; -- 0: pull SCL low
    sda_i     : in  std_logic;
    sda_t     : out std_logic  -- 0: pull SDA low
  );
end i2c_sender;

architecture behave_i2c_sender of i2c_sender is
  attribute ASYNC_REG : string;

  -- a quarter of a bit: Fclk / (FI2Cclk * 4)
  constant C_quarter : natural := 200;

  type T_writereg is record
    addr, reg, val : std_logic_vector(7 downto 0);
  end record;
  constant C_entries : natural := 69;
  type T_init_sequence is array (0 to 127) of T_writereg;
  constant C_init_sequence : T_init_sequence := (
    -----------------------------------
    -- ADV7511 Video out main register
    -----------------------------------
    -- Power cycle
    (addr => x"72", reg => x"41", val => x"40"), --  7 Power Down
    (addr => x"72", reg => x"41", val => x"10"), --  7 Power Up
    (addr => x"72", reg => x"d6", val => x"10"), --  Force HPD high (Power on), TMDS soft turn on
    -- Setup mandatory registers
    (addr => x"72", reg => x"98", val => x"03"), -- ADI required Write
    (addr => x"72", reg => x"99", val => x"02"), -- ADI required Write
    (addr => x"72", reg => x"9a", val => x"e0"), -- ADI required Write
    (addr => x"72", reg => x"9c", val => x"30"), -- ADI required Write
    (addr => x"72", reg => x"9d", val => x"01"), -- ADI required Write
    (addr => x"72", reg => x"a2", val => x"a4"), -- ADI required Write
    (addr => x"72", reg => x"a3", val => x"a4"), -- ADI required Write
    (addr => x"72", reg => x"e0", val => x"d0"), -- ADI required Write
    (addr => x"72", reg => x"f9", val => x"00"), -- ADI required Write
    (addr => x"72", reg => x"d0", val => x"3e"), -- ADI required Write
    -- Setup video input mode
    (addr => x"72", reg => x"48", val => x"20"), -- DDR alignment [35:24]
    (addr => x"72", reg => x"15", val => x"25"), -- Input 444 (RGB or YCrCb) with Separate Syncs DDR, 48kHz audio
    (addr => x"72", reg => x"16", val => x"38"), -- 8 bit, style 1, falling edge
    (addr => x"72", reg => x"17", val => x"02"), -- 12 bit, style 1, falling edge, 16:9
    (addr => x"72", reg => x"18", val => x"00"), -- CSC disabled
    (addr => x"72", reg => x"55", val => x"00"), -- 0 default
    (addr => x"72", reg => x"56", val => x"18"), -- 16:9, active same as aspect ratio
    -- (addr => x"ff", reg => x"48", val => x"28"), -- 11 0 default
    -- Set output mode
    (addr => x"72", reg => x"af", val => x"06"), -- 04 for DVI, 06 for HDMI
    (addr => x"72", reg => x"40", val => x"c0"), -- GC and SPD Package Enable
    (addr => x"72", reg => x"4a", val => x"80"), -- Auto Checksum Enable
    -- Tell the display the resolution
    (addr => x"72", reg => x"3c", val => x"04"), -- VIC to 720p @ 60Hz
    (addr => x"72", reg => x"d1", val => x"ff"), -- Nbr of times to search for good phase
    (addr => x"72", reg => x"de", val => x"9c"), -- ADI required write
    (addr => x"72", reg => x"e4", val => x"9c"), -- ADI required write
    (addr => x"72", reg => x"94", val => x"c0"), -- Enable HDP interrupt
    -- Clear the HPD and Monitor Sense interrupt flags.  WRITING 1 CLEARS:
    -- "the system controller must write a 1 to the interrupt register to clear
    -- the register and set the interrupt pin back to inactive.  The pin will
    -- remain active until each active interrupt register is cleared"
    -- (ADV7511 Programming Guide, 4.11, doc/ADV7511_Programming_Guide.pdf).
    -- This wrote 0x00, which clears nothing: after the first hot-plug event
    -- the flag stayed set and dv_int stayed active.
    (addr => x"72", reg => x"96", val => x"c0"), -- Clear HPD + Monitor Sense flags
    (addr => x"72", reg => x"fa", val => x"00"), -- Nbr of times to search for good phase
    -- Set the video clock delay
    (addr => x"72", reg => x"ba", val => x"00"), -- Configure clock delay -1.2ns (0xBA[7:5] = 000; 2026-10-10, the bus is hold-limited)
    -- Audio I2S
    (addr => x"72", reg => x"01", val => x"00"), -- N = 6144
    (addr => x"72", reg => x"02", val => x"18"), -- N and CTS for 48kHz @ 74.25 MHz pixel clock
    (addr => x"72", reg => x"03", val => x"00"), -- CTS is calculated
    -- (addr => x"72", reg => x"06", val => x"0a"), -- [7]=1 CTS to automatic
    (addr => x"72", reg => x"0a", val => x"00"), --
    (addr => x"72", reg => x"0c", val => x"3c"), -- s0-s3 channel I2S
    (addr => x"72", reg => x"14", val => x"02"), -- 16bit samples
    (addr => x"72", reg => x"44", val => x"39"), -- audio packet enable, AVI infroframe, audio info frame
    (addr => x"72", reg => x"73", val => x"01"), --
    -------------------------
    -- Set Source Product Description Infoframe (SPD)
    -------------------------
    -- Gives name to device
    -- Without a title the device is not detected
    -- 83 01 19 40 41 42 43 44 45 00 00 30 31 32 33 34
    (addr => x"70", reg => x"1f", val => x"80"), -- Allow config of new packet, while sending previous data
    (addr => x"70", reg => x"00", val => x"83"), -- Packet type 3
    (addr => x"70", reg => x"01", val => x"01"), -- Version 1
    (addr => x"70", reg => x"02", val => x"19"), -- Length 19
    (addr => x"70", reg => x"03", val => x"40"), --
    (addr => x"70", reg => x"04", val => x"41"), --
    (addr => x"70", reg => x"05", val => x"42"), --
    (addr => x"70", reg => x"04", val => x"43"), --
    (addr => x"70", reg => x"07", val => x"44"), --
    (addr => x"70", reg => x"08", val => x"45"), --
    (addr => x"70", reg => x"09", val => x"00"), --
    (addr => x"70", reg => x"0a", val => x"00"), --
    (addr => x"70", reg => x"0b", val => x"30"), --
    (addr => x"70", reg => x"0c", val => x"31"), --
    (addr => x"70", reg => x"0d", val => x"32"), --
    (addr => x"70", reg => x"0e", val => x"33"), --
    (addr => x"70", reg => x"0f", val => x"34"), --
    (addr => x"70", reg => x"10", val => x"00"), --
    (addr => x"70", reg => x"11", val => x"00"), --
    (addr => x"70", reg => x"12", val => x"00"), --
    (addr => x"70", reg => x"1f", val => x"00"), -- send new information, latch current data to buffer

    ---------------------
    -- MAX9850+ Audio out
    ---------------------
    (addr => x"20", reg => x"02", val => x"59"), -- -29.5 dB (Pg 24 datasheet)
    (addr => x"20", reg => x"03", val => x"40"), -- GPIO high impedance, no zero detect
    (addr => x"20", reg => x"04", val => x"00"), -- disable interrupts
    (addr => x"20", reg => x"05", val => x"FD"), -- Power on, Mclk enable, charge pump enable, headphone out enable, DAC enable
    (addr => x"20", reg => x"06", val => x"00"), -- Transparent internal clock devider
    (addr => x"20", reg => x"07", val => x"40"), -- Use internal oscillator for charge pump
    (addr => x"20", reg => x"08", val => x"00"), -- Non intereger mode 45C5 +- 48Khz
    (addr => x"20", reg => x"09", val => x"00"), --
    (addr => x"20", reg => x"0a", val => x"08"), -- Slave mode, 16 bits
    others => (addr => x"ff", reg => x"ff", val => x"ff") -- not sent
  );

  signal entry  : unsigned(6 downto 0) := (others => '0');
  signal slot   : unsigned(4 downto 0) := (others => '0'); -- 0 START, 1..27 three bytes with their acknowledges, 28 STOP
  signal phase  : unsigned(1 downto 0) := (others => '0'); -- quarter of the slot
  signal div    : unsigned(7 downto 0) := (others => '0');
  signal run    : std_logic := '1';
  signal scl    : std_logic := '1';
  signal sda    : std_logic := '1';
  signal scl_s  : std_logic_vector(1 downto 0) := "11";
  signal sda_s  : std_logic_vector(2 downto 0) := "111";
  attribute ASYNC_REG of scl_s : signal is "TRUE";
  attribute ASYNC_REG of sda_s : signal is "TRUE";
  signal active : std_logic := '0';                        -- between a START and a STOP on the bus

begin

  scl_t <= scl;
  sda_t <= sda;

  process(clk)
    variable w    : T_writereg;
    variable bits : std_logic_vector(0 to 31);
  begin
    if rising_edge(clk) then
      scl_s <= scl_s(0) & scl_i;
      sda_s <= sda_s(1 downto 0) & sda_i;
      if scl_s(1) = '1' and sda_s(2) /= sda_s(1) then
        active <= sda_s(2);
      end if;

      w    := C_init_sequence(to_integer(entry));
      bits := '1' & w.addr & '1' & w.reg & '1' & w.val & "11111";
      sda  <= bits(to_integer(slot));
      scl  <= phase(1) xor phase(0);
      if slot = 0 then
        sda <= not phase(1);
        scl <= not (phase(1) and phase(0));
      elsif slot = 28 then
        sda <= phase(1);
        scl <= phase(1) or phase(0);
      end if;

      if rst = '1' or run = '0' then
        run    <= rst;
        sda    <= '1';
        scl    <= '1';
        slot   <= (others => '0');
        phase  <= (others => '0');
        div    <= (others => '0');
        active <= '0';
      elsif scl = '1' and scl_s(1) = '0' then
        null;                                              -- somebody else holds the clock
      elsif slot = 0 and phase(1) = '0' and active = '1' then
        phase <= (others => '0');                          -- ... or the bus: START half a bit after its STOP
        div   <= (others => '0');
      elsif div /= C_quarter - 1 then
        div <= div + 1;
      else
        div   <= (others => '0');
        phase <= phase + 1;
        if phase = 3 then
          slot <= slot + 1;
          if slot = 28 then
            slot  <= (others => '0');
            entry <= entry + 1;
            if entry = C_entries - 1 then
              entry <= (others => '0');
              run   <= '0';
            end if;
          end if;
        end if;
      end if;
    end if;
  end process;

end behave_i2c_sender;
