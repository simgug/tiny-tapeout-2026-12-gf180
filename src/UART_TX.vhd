-- Title: UART TX
-- Author: Simone Guglielmino
-- Version: 1.2.0
-- Date: 08.08.2026
-- Description:
--      IP that implement a minimal 8N1 UART transmitter:
--      - 1 start bit
--      - 8 data bits
--      - NO parity
--      - 1 stop bit
--
--
--                  START   0     1     2     3     4     5     6     7   STOP1  ...
--
--    1 -----|-----|     |-----|     |-----|     |-----|     |-----|     |-----|-----
-- TX              |     |     |     |     |     |     |     |     |     |
--    0            |-----|     |-----|     |-----|     |-----|     |-----|
--
--      The IP loads an 8-bit value into a shift register, appends a '0' (Start bit)
--      at the beginning, and then shift right shift (MSB -> LSB) them to the output.

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;

entity AXI4S_TO_UART_TX is
    Generic (
        UART_CLK_HZ     :     POSITIVE := 2_000_000;
        SYS_CLK_HZ      :     POSITIVE := 100_000_000
    );
    Port (
        CLK             : in  STD_LOGIC := '0';
        RST             : in  STD_LOGIC := '0';

        -- UART
        UART_TX         : out STD_LOGIC := '0';

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    : in  STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
        S_AXIS_TVALID   : in  STD_LOGIC := '0';
        S_AXIS_TREADY   : out STD_LOGIC := '0'
    );
end AXI4S_TO_UART_TX;

architecture RTL of AXI4S_TO_UART_TX is

    constant BIT_FULL_PERIOD    : POSITIVE := SYS_CLK_HZ / UART_CLK_HZ;

    constant IDLE               : STD_LOGIC := '1';                             -- IDLE state (defined so that S_AXIS_TREADY = IDLE).
    constant TX                 : STD_LOGIC := '0';                             -- RX state (not IDLE).
    signal   STATE              : STD_LOGIC := IDLE;                            -- FSM state (preferred to enum to specify encoding).

    signal TC                   : INTEGER range 0 to BIT_FULL_PERIOD - 1 := 0;
    -- Tick counter
    signal BC                   : INTEGER range 0 to 9 := 0;
    -- Bit counter (1 Start + 8 Data + 1 Stop)

    signal DATA                 : STD_LOGIC_VECTOR(8 downto 0) := (others => '1');
    -- DATA to be transmitted (1 Start bit + 8 Data bits)

begin

    assert SYS_CLK_HZ mod UART_CLK_HZ = 0
        report "System clock must be an integer multiple of the UART rate"
        severity failure;

    assert SYS_CLK_HZ / UART_CLK_HZ >= 16
        report "System clock is recommended to be at least 16 times the UART rate"
        severity warning;

    S_AXIS_TREADY   <= STATE;

    UART_pr : process (CLK)
    begin
        if rising_edge(CLK) then
            if (RST = '1') then
                STATE   <= IDLE;
                DATA    <= (others => '1');
            else
                if (STATE = IDLE) then
                    if (S_AXIS_TVALID = '1') then                               -- If AXI4-Stream handshake occurrs
                        STATE   <= TX;
                        DATA    <= S_AXIS_TDATA & '0';                          -- [B7, B6, ..., B1, B0, 0]
                        TC      <= 0;
                        BC      <= 0;
                    end if;
                else
                    if (TC < BIT_FULL_PERIOD - 1) then
                        TC  <= TC + 1;
                    else
                        TC      <= 0;
                        DATA    <= '1' & DATA(8 downto 1);                      -- [B7, B6, ..., B1, B0, 0] -> [1, B7, B6, ..., B1, B0] -> [1, 1, B7, B6, ..., B2, B1]
                        if (BC < 9) then
                            BC  <= BC + 1;
                        else
                            STATE   <= IDLE;
                            BC      <= 0;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

    UART_TX <= DATA(0);

end RTL;
