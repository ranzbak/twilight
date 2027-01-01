library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.numeric_std.ALL;

entity cornerturn is
port
(
	clk : in std_logic;
	reset_n : in std_logic;
	d : in std_logic_vector(15 downto 0);
	q : out std_logic_vector(15 downto 0);
	wr : in std_logic;
	req : in std_logic;
	ack : out std_logic
);
end entity;

architecture RTL of cornerturn is

-- The buffer as two RAMs, of the even and the odd words.  An output word is one plane's two bits of eight words,
-- {buf(k)(plane+8), buf(k)(plane)}: four clocks, two words of the buffer each, collect the next one as soon as
-- an access is done.  So a read that comes five clocks after the last access, or later, is acknowledged
-- at once; that is the distance within a long access (TG68K.vhd).  A quicker one waits, three clocks at most.

type half is array(0 to 7) of std_logic_vector(15 downto 0);
signal even  : half := (others=>(others=>'0'));
signal odd   : half := (others=>(others=>'0'));
signal wrptr : unsigned(3 downto 0) := (others=>'0');
signal nxt   : unsigned(3 downto 0) := (others=>'0');		-- the next word to be read: plane (3:1), words 0-7 or 8-15
signal cnt   : unsigned(2 downto 0) := (others=>'0');		-- 4: all of it is in col
signal col   : std_logic_vector(15 downto 0) := (others=>'0');
signal eq, oq : std_logic_vector(15 downto 0);
signal done  : std_logic := '0';		-- this access has been taken

begin

-- In:
-- (0)(15:8) ABCDEFGH  (0)(7:0) IJKLMNOP      (1)(15:0) QRSTUVWX  (1)(7:0) YZ012345
-- (2)(15:8) abcdefgh  (2)(7:0) ijklmnop      (3)(15:0) qrstuvwx  (3)(7:0) yz6789#$
-- (4)(0) ....      (4)(8) .....

-- Out:
-- AIQYaiqy ........   ........ ........
-- BJRZbjrz ........   ........ ........
-- CKS0cks6 ........   ........ ........
-- ........ ........   ........ ........

-- 0,15:8 -> 0(15),0(7), 1(15),1(7), 2(15),2(7) ....
-- 0, 7:0 -> 4(15),4(7), 5(15),5(7), 6(15),6(7) ...

-- 1,15:8 -> 8(15),8(7), 9(15),9(7), 10(15),10(7) ....
-- 1, 7:0 -> 12(15),12(7), 13(15),13(7), 14(15),14(7) ...

-- 2,15:8 -> 0(14),0(6), 1(14),1(6), 2(14),2(6) ....
-- 2, 7:0 -> 4(14),4(6), 5(14),5(6), 6(14),6(6) ...

	ack <= done;
	eq  <= even(to_integer(nxt(0) & cnt(1 downto 0)));
	oq  <= odd(to_integer(nxt(0) & cnt(1 downto 0)));

	process(clk)
		variable p : integer range 0 to 7;
	begin
		if rising_edge(clk) then
			if cnt(2)='0' then
				p   := to_integer(nxt(3 downto 1));
				col <= col(11 downto 0) & eq(p+8) & eq(p) & oq(p+8) & oq(p);
				cnt <= cnt+1;
			end if;
			if req='0' then
				done<='0';
			elsif done='0' and (wr='1' or cnt(2)='1') then
				done<='1';
				cnt<=(others=>'0');
				if wr='1' then
					nxt<=(others=>'0');
					if wrptr(0)='0' then
						even(to_integer(wrptr(3 downto 1)))<=d;
					else
						odd(to_integer(wrptr(3 downto 1)))<=d;
					end if;
					wrptr<=wrptr+1;
				else
					wrptr<=(others=>'0');
					q<=col;
					nxt<=nxt+1;
				end if;
			end if;
		end if;
	end process;

end architecture;
