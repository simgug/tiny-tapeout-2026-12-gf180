-- Title: UART RX
-- Author: Simone Guglielmino
-- Version: 1.1.0
-- Date: 08.08.2026
-- Description:
--      IP that implement a minimal 8N1 UART receiver:
--      - 1 start bit
--      - 8 data bits
--      - NO parity
--      - 1 stop bit (ignored)
--
--      Data bits are sampled at the middle of the bit period. Stop bit is ignored.
--
--                  START   0     1     2     3     4     5     6     7   STOP1  ...
--
--    1 -----|-----|     |--x--|     |--x--|     |--x--|     |--x--|     |-----|-----
-- RX              |     |     |     |     |     |     |     |     |     |
--    0            |--0--|     |--x--|     |--x--|     |--x--|     |--x--|
--
--    0: marks where start bit is accepted as valid.
--    x: makrs where data bits are sampled.

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;

entity UART_RX_TO_AXI4S is
    Generic (
        UART_CLK_HZ     :     POSITIVE := 2_000_000;
        SYS_CLK_HZ      :     POSITIVE := 100_000_000
    );
    Port (
        RST             : in  STD_LOGIC := '0';
        CLK             : in  STD_LOGIC := '0';

        -- UART
        UART_RX         : in  STD_LOGIC := '0';

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    : out STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
        M_AXIS_TVALID   : out STD_LOGIC := '0';
        M_AXIS_TREADY   : in  STD_LOGIC := '0'
    );
end UART_RX_TO_AXI4S;

architecture RTL of UART_RX_TO_AXI4S is

    signal DIN                  : STD_LOGIC_VECTOR(1 downto 0) := (others => '0');
    -- Sync RX data to FPGA internal clock

    constant BIT_FULL_PERIOD    : POSITIVE := SYS_CLK_HZ / UART_CLK_HZ;
    constant BIT_HALF_PERIOD    : POSITIVE := BIT_FULL_PERIOD / 2;
    -- RX data is sampled in the middle of the bit period

    signal TC                   : INTEGER range 0 to BIT_FULL_PERIOD - 1 := 0;
    -- Tick counter
    signal BC                   : INTEGER range 0 to 8 := 0;
    -- Bit counter ( 8 Data + 1 Stop)

    constant IDLE               : STD_LOGIC_VECTOR(1 downto 0) := "00";
    constant RX                 : STD_LOGIC_VECTOR(1 downto 0) := "01";
    constant SEND_D             : STD_LOGIC_VECTOR(1 downto 0) := "10";
    signal   STATE              : STD_LOGIC_VECTOR(1 downto 0) := IDLE;

    signal DATA                 : STD_LOGIC_VECTOR(8 downto 0) := (others => '0');
    -- Received DATA  (8 Data bits + 1 Stop bit)

begin

    assert SYS_CLK_HZ mod UART_CLK_HZ = 0
        report "System clock must be an integer multiple of the UART rate"
        severity failure;

    assert SYS_CLK_HZ / UART_CLK_HZ >= 16
        report "System clock is recommended to be at least 16 times the UART rate"
        severity warning;

    UART_pr : process (CLK)
    begin
        if rising_edge(CLK) then
            if (RST = '1') then
                STATE   <= IDLE;
                TC      <= 0;
                BC      <= 0;
                DATA    <= (others => '0');
                DIN     <= (others => '1');
            else
                DIN <= UART_RX & DIN(1);                                        -- Syncs incoming UART RX to FPGA clock
                case STATE is
                    when IDLE   =>
                        if (DIN(0) = '1') then
                            TC  <= 0;
                        elsif (TC = BIT_HALF_PERIOD - 1) then                   -- If start bit lasts at least half a BIT_TIME, it is accepted as valid.
                            STATE   <= RX;
                            TC      <= 0;
                            BC      <= 0;
                        else
                            TC  <= TC + 1;
                        end if;
                    when RX     =>
                        if (TC < BIT_FULL_PERIOD - 1) then
                            TC  <= TC + 1;
                        else                                                    -- Samples @ (BC + 0.5) * BIT_TIME (middle of each data bit).
                            DATA    <= DIN(0) & DATA(8 downto 1);
                            TC      <= 0;
                            if (BC < 8) then
                                BC  <= BC + 1;
                            else
                                STATE   <= SEND_D;
                                BC      <= 0;
                            end if;
                        end if;
                    when SEND_D =>
                        if (M_AXIS_TREADY = '1') then                           -- If AXI4-Stream handshake occurrs
                            STATE   <= IDLE;
                            TC      <= 0;
                        end if;
                    when others =>
                        STATE   <= IDLE;
                end case;
            end if;
        end if;
    end process;

    M_AXIS_TVALID   <= STATE(1);
    M_AXIS_TDATA    <= DATA(7 downto 0);

end RTL;
