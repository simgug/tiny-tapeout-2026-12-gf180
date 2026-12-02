-- Complete hierarchy in one .vhdl source for Tiny Tapeout per-file conversion.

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
                TC      <= 0;
                BC      <= 0;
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

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity tt_um_simgug is
    Generic (
        UART_CLK_HZ     :     POSITIVE := 2_000_000;
        SYS_CLK_HZ      :     POSITIVE := 32_000_000
    );
    Port (
        ui_in           : in  STD_LOGIC_VECTOR(7 downto 0);
        uo_out          : out STD_LOGIC_VECTOR(7 downto 0);
        uio_in          : in  STD_LOGIC_VECTOR(7 downto 0);
        uio_out         : out STD_LOGIC_VECTOR(7 downto 0);
        uio_oe          : out STD_LOGIC_VECTOR(7 downto 0);
        ena             : in  STD_LOGIC;
        clk             : in  STD_LOGIC;
        rst_n           : in  STD_LOGIC
    );
end tt_um_simgug;

architecture RTL of tt_um_simgug is

    signal RST          : STD_LOGIC;

    signal TDATA        : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal TVALID       : STD_LOGIC := '0';
    signal TREADY       : STD_LOGIC := '0';

begin

    RST <= not rst_n;
    uo_out(7 downto 1) <= (others => '0');
    uio_out <= (others => '0');
    uio_oe <= (others => '0');
    -- ena is advisory; the UART runs continuously while clk is supplied.

    u_UART_RX : entity work.UART_RX_TO_AXI4S
        generic map (
            UART_CLK_HZ     => UART_CLK_HZ,
            SYS_CLK_HZ      => SYS_CLK_HZ
        )
        port map (
            RST             => RST,
            CLK             => CLK,

            UART_RX         => ui_in(0),

            M_AXIS_TDATA    => TDATA,
            M_AXIS_TVALID   => TVALID,
            M_AXIS_TREADY   => TREADY
        );

    u_UART_TX : entity work.AXI4S_TO_UART_TX
        generic map (
            UART_CLK_HZ     => UART_CLK_HZ,
            SYS_CLK_HZ      => SYS_CLK_HZ
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            UART_TX         => uo_out(0),

            S_AXIS_TDATA    => TDATA,
            S_AXIS_TVALID   => TVALID,
            S_AXIS_TREADY   => TREADY
        );

end RTL;
