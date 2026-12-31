library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;

entity akiko is
    generic(
        havertg   : boolean := true;
        haveaudio : boolean := true;
        havec2p   : boolean := true;
        -- the RTG video memory is the Zorro III RTG card only (RTG_DDR3,
        -- findings/rtg-review/rtg-ddr3.md): ID bit 0, so minimig.card does
        -- not fall back to Zorro II RAM the scan-out cannot read
        rtg_card_only : boolean := false;
        -- Apollo's palette and old pointer, eg below (plan/complete/eaga.md, S05)
        eaga      : boolean := false
    );
    port(
        clk            : in  std_logic;
        reset_n        : in  std_logic;
        addr           : in  std_logic_vector(10 downto 0);
        req            : in  std_logic;
        wr             : in  std_logic;
        ack            : out std_logic;
        -- eaga: addr is $DFFxxx's, not $B8xxxx's: $DFF388 L the palette [number, R, G, B],
        -- $DFF3A2-3A7 and $DFF800-83F the old pointer (rtl/rtg/rtg_sprite.v): eg_spr_we,
        -- bit 0 its colours, bit 1 its image; level while req
        eg             : in  std_logic := '0';
        eg_spr_we      : out std_logic_vector(1 downto 0);
        -- the Copper's writes to $DFF388 (rtl/eaga/eaga_tap.v): a change of pal_tgl is one, pal stands then for 64 clocks and more
        pal_tgl        : in  std_logic := '0';
        pal            : in  std_logic_vector(31 downto 0) := (others => '0');
        d              : in  std_logic_vector(15 downto 0);
        q              : out std_logic_vector(15 downto 0);
        -- Host interface
        host_req       : out std_logic;
        host_ack       : in  std_logic;
        host_q         : in  std_logic_vector(15 downto 0);
        -- RTG signals
        rtg_addr       : out std_logic_vector(25 downto 4);
        rtg_vbend      : out std_logic_vector(6 downto 0);
        rtg_ext        : out std_logic;
        rtg_pixelclock : out std_logic_vector(3 downto 0);
        rtg_clut       : out std_logic;
        rtg_16bit      : out std_logic;
        rtg_clut_idx   : in  std_logic_vector(7 downto 0);
        rtg_clut_r     : out std_logic_vector(7 downto 0);
        rtg_clut_g     : out std_logic_vector(7 downto 0);
        rtg_clut_b     : out std_logic_vector(7 downto 0);
        -- RTG mouse sprite writes (rtl/rtg/rtg_sprite.v): bit 0 its registers
        -- at 0xb80180-1ff, bit 1 its image at 0xb80300-3ff; bit 2 the RTG
        -- registers at 0xb80100-17f (rtl/rtg/rtg_linegen.v); level while req
        rtg_spr_we     : out std_logic_vector(2 downto 0);
        -- RTG blitter (rtl/rtg/rtg_blit.v, R8): its registers at 0xb801c0-1df,
        -- level while req; a read there returns its status (rtg_blit.v)
        rtg_blt_we     : out std_logic;
        rtg_blt_q      : in  std_logic_vector(15 downto 0) := (others => '0');
        -- RTG CRTC (rtl/rtg/rtg_crtc.v, R9): its window 0xb80160-17f written
        -- (level while req), and what a read there returns (its status)
        rtg_crtc_we    : out std_logic;
        rtg_crtc_q     : in  std_logic_vector(15 downto 0) := X"8320";
        -- Audio signals
        audio_buf      : in  std_logic;
        audio_ena      : out std_logic;
        audio_int      : out std_logic
    );
end entity;

architecture rtl of akiko is

    signal id_q   : std_logic_vector(15 downto 0);
    signal id_sel : std_logic;
    signal id_ack : std_logic;
    signal ct_sel : std_logic;
    signal ct_q   : std_logic_vector(15 downto 0);
    signal ct_ack : std_logic;

    signal host_sel   : std_logic;
    signal host_ack_d : std_logic;

    signal rtg_sel    : std_logic;
    signal rtg_ack    : std_logic;
    signal clut_sel   : std_logic;
    signal spr_sel    : std_logic;
    signal crtc_sel   : std_logic;
    signal img_sel    : std_logic;
    signal blt_sel    : std_logic;
    signal clut_wr    : std_logic;
    signal clut_idx_w : std_logic_vector(7 downto 0);
    signal eg_on      : std_logic;
    signal pal_sel    : std_logic;
    signal pal_no     : std_logic_vector(7 downto 0);
    signal clut_high  : std_logic_vector(7 downto 0);
    type clutarray is array (0 to 255) of std_logic_vector(31 downto 0);
    signal clut       : clutarray;
    attribute ram_style : string;
    attribute ram_style of clut : signal is "block";     -- else 176 LUTs
    signal clut_rgb   : std_logic_vector(31 downto 0);
    signal clut_cpu   : std_logic;      -- the CPU writes a colour in this clock; the Copper's waits for it, a few clocks at most
    signal clut_wa    : std_logic_vector(7 downto 0);
    signal clut_wd    : std_logic_vector(23 downto 0);
    signal pal_seen   : std_logic := '0';

    signal ahi_sel      : std_logic;
    signal ahi_q        : std_logic_vector(15 downto 0);
    signal audio_intena : std_logic;
    signal audio_buf_d  : std_logic;

begin

    -- ID Register

    id_sel <= '1' when addr(7 downto 2) = X"0" & "00" and eg_on = '0' else '0';
    id_q   <= X"C0CA" when addr(1) = '0' else X"CAFE";
    id_ack <= req and id_sel;

    -- Cornerturn for Chunky to Planar

    ct_sel <= '1' when addr(7 downto 2) = X"3" & "10" and eg_on = '0' else '0'; -- Cornerturn at 0xb80038

    c2p : if havec2p generate
        myc2p : entity work.cornerturn
            port map(
                clk     => clk,
                reset_n => reset_n,
                d       => d,
                q       => ct_q,
                wr      => wr,
                req     => req and ct_sel,
                ack     => ct_ack
            );
    end generate;

    noc2p : if havec2p = false generate
        ct_ack <= '0';
    end generate;

    -- Host interface
    -- Defer any requests not handled by the Cornerturn or RTG to the host CPU

    host_sel <= not (rtg_sel or clut_sel or ahi_sel or ct_sel or spr_sel or img_sel or blt_sel or eg_on);
    host_req <= req and host_sel;

    -- Audio registers

    ahi_sel <= '1' when addr(10 downto 8) = "010" and eg_on = '0' else '0'; -- Audio registers at 0xb802xx

    process(clk)
    begin
        if rising_edge(clk) then
            if reset_n = '0' then
                audio_intena <= '0';
                audio_int    <= '0';
                audio_ena    <= '0';
            elsif haveaudio then
                -- Trigger an interrupt when the buffer flips
                audio_buf_d <= audio_buf;
                if audio_buf_d /= audio_buf then
                    audio_int <= audio_intena;
                end if;

                if ahi_sel = '1' and req = '1' then
                    if wr = '1' then    -- Write cycle
                        case addr(4 downto 1) is
                            when X"0" =>
                                audio_ena    <= d(0);
                                audio_int    <= '0'; -- Clear interrupt on write
                                audio_intena <= d(1);
                            when others =>
                                null;
                        end case;
                    else                -- Read cycle
                        ahi_q(15 downto 1) <= (others => '0');
                        ahi_q(0)           <= audio_buf;
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- RTG registers and CLUT

    rtg_sel    <= '1' when addr(10 downto 7) = "0010" and eg_on = '0' else '0'; -- RTG registers at 0xb80100 - 17f
    -- the blitter (R8) takes 0xb801c0 - 1df out of the sprite window, which
    -- decodes addr(4:1) only (rtg_sprite.v uses 0xb80180 - 193)
    blt_sel    <= '1' when addr(10 downto 5) = "001110" and havertg and eg_on = '0' else '0'; -- blitter registers at 0xb801c0 - 1df
    spr_sel    <= '1' when addr(10 downto 7) = "0011" and blt_sel = '0' and eg_on = '0' else '0'; -- sprite registers at 0xb80180 - 1ff
    crtc_sel   <= '1' when addr(10 downto 5) = "001011" and eg_on = '0' else '0'; -- of them the CRTC at 0xb80160 - 17f
    img_sel    <= '1' when addr(10 downto 8) = "011" and eg_on = '0' else '0'; -- sprite image at 0xb80300 - 3ff
    clut_sel   <= '1' when addr(10) = '1' and eg_on = '0' else '0'; -- RTG CLUT at 0xb80400 - 7ff
    eg_on      <= eg when eaga and havertg else '0';
    pal_sel    <= '1' when eg_on = '1' and addr(10 downto 2) = "011100010" else '0';     -- $DFF388
    eg_spr_we(0) <= '1' when (req and wr and eg_on) = '1' and addr(10 downto 3) = "01110100" else '0';     -- $DFF3A2 - 3A7
    eg_spr_we(1) <= '1' when (req and wr and eg_on) = '1' and addr(10 downto 6) = "00000" else '0';        -- $DFF800 - 83F
    clut_idx_w <= pal_no when eg_on = '1' else
                  addr(9 downto 2);     -- 256 CLUT entries mapped from b80400 - b807ff
    clut_wr    <= wr and addr(1);       -- Write 32-bit clut entry on write to lower word.

    rtg_ack <= req and (rtg_sel or clut_sel or spr_sel or img_sel or blt_sel or eg_on);

    rtg_spr_we(0) <= req and wr and spr_sel when havertg else '0';
    rtg_spr_we(1) <= req and wr and img_sel when havertg else '0';
    rtg_blt_we    <= req and wr and blt_sel;
    rtg_crtc_we   <= req and wr and crtc_sel when havertg else '0';
    rtg_spr_we(2) <= req and wr and rtg_sel when havertg else '0';

    rtg_clut_r <= clut_rgb(23 downto 16);
    rtg_clut_g <= clut_rgb(15 downto 8);
    rtg_clut_b <= clut_rgb(7 downto 0);

    clut_cpu <= req and clut_wr and (clut_sel or pal_sel) when havertg else '0';
    clut_wa  <= clut_idx_w when not eaga or clut_cpu = '1' else pal(31 downto 24);
    clut_wd  <= clut_high & d when not eaga or clut_cpu = '1' else pal(23 downto 0);

    process(clk)
    begin
        if rising_edge(clk) then

            clut_rgb <= clut(to_integer(unsigned(rtg_clut_idx)));
            if clut_cpu = '1' or (eaga and havertg and pal_seen /= pal_tgl) then
                clut(to_integer(unsigned(clut_wa))) <= X"00" & clut_wd;
            end if;
            if clut_cpu = '0' then
                pal_seen <= pal_tgl;
            end if;

            if havertg then

                -- RTG registers.  Will need a secondary framebuffer address to support
                -- screen dragging, but I suspect screen dragging will cause a display "ReThink"
                -- and thus mess with the AGA registers, so will probably need a full CRTC too.
                if req = '1' and wr = '1' then
                    if rtg_sel = '1' and crtc_sel = '0' then
                        case addr(4 downto 1) is
                            when X"0" => -- High word of framebuffer address
                                rtg_addr(25 downto 16) <= d(9 downto 0);
                            when X"1" => -- Low word of framebuffer address
                                rtg_addr(15 downto 4) <= d(15 downto 4);
                            when X"2" => -- CLUT (15) : Extend (14) : VBEnd(n downto 6) : PixelClock (3 downto 0)
                                rtg_pixelclock <= d(3 downto 0);
                                rtg_vbend      <= d(rtg_vbend'high + 6 downto 6);
                                rtg_clut       <= d(15);
                                rtg_ext        <= d(14);
                            when X"3" => -- PixelFormat - 16bit (0) 
                                rtg_16bit <= d(0);
                            when others =>
                                null;
                        end case;
                    end if;
                    if (clut_sel or pal_sel) = '1' and clut_wr = '0' then
                        clut_high <= d(7 downto 0);
                        if eaga then
                            pal_no <= d(15 downto 8);
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- CPU read cycles

    q <= ct_q when ct_sel = '1' else
         host_q when host_sel = '1' else
         ahi_q when ahi_sel = '1' else
         id_q when id_sel = '1' else
         rtg_blt_q when blt_sel = '1' else
         rtg_crtc_q when crtc_sel = '1' else
         X"8321" when rtg_sel = '1' and rtg_card_only else
         X"8320" when rtg_sel = '1'     -- just ID number from RTG registers
         else
         X"ffff";

    process(clk)
    begin
        if rising_edge(clk) then
            if host_ack = '1' then
                host_ack_d <= '1';
            end if;
            if (req and host_sel) = '0' then
                host_ack_d <= '0';
            end if;

            ack <= ct_ack or id_ack or rtg_ack or host_ack_d;

        end if;
    end process;

end architecture;

