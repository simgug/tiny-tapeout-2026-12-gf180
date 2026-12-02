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


-- Released bridge and dependencies: simgug/fpga-utilities v0.3.0.
-- Units below are unmodified; see third_party/fpga-utilities/README.md.

-- Title: AXI4-Stream FIFO
-- Author: Simone Guglielmino
-- Version: 0.2.0
-- Date: 06.08.2026
-- Description: 
--      FIFO with AXI4-Stream interface

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4S_FIFO is
    Generic (
        FIFO_WIDTH      :       POSITIVE    := 8;
        FIFO_DEPTH      :       POSITIVE    := 2048
    );
    Port (
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    :   in  STD_LOGIC_VECTOR(FIFO_WIDTH - 1 downto 0);
        S_AXIS_TVALID   :   in  STD_LOGIC;
        S_AXIS_TREADY   :   out STD_LOGIC;

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    :   out STD_LOGIC_VECTOR(FIFO_WIDTH - 1 downto 0);
        M_AXIS_TVALID   :   out STD_LOGIC;
        M_AXIS_TREADY   :   in  STD_LOGIC
    );
end AXI4S_FIFO;

architecture RTL of AXI4S_FIFO is

    signal WREADY       : STD_LOGIC := '0';

    constant P_WIDTH    : POSITIVE := integer(ceil(log2(real(FIFO_DEPTH))));
    
    signal WP           : UNSIGNED(P_WIDTH downto 0) := (others => '0');        -- One more bit to account for wrap around
    signal RP           : UNSIGNED(P_WIDTH downto 0) := (others => '0');        -- One more bit to account for wrap around

    signal OCCUPANCY    : NATURAL range 0 to FIFO_DEPTH := 0;

    type FIFO_type is array (0 to FIFO_DEPTH - 1) of STD_LOGIC_VECTOR(FIFO_WIDTH - 1 downto 0);
        signal FIFO         : FIFO_type := (others => (others => '0'));

    signal EMPTY        : STD_LOGIC := '0';
    signal FULL         : STD_LOGIC := '0';

    signal PUSH         : STD_LOGIC := '0';
    signal POP          : STD_LOGIC := '0';

    signal RDATA        : STD_LOGIC_VECTOR(FIFO_WIDTH - 1 downto 0) := (others => '0');
    signal RVALID       : STD_LOGIC := '0';

begin

    assert (2 ** P_WIDTH = FIFO_DEPTH) and (FIFO_DEPTH > 1)
        report "FIFO_DEPTH must be a power of 2" 
        severity failure;

    OCCUPANCY       <= to_integer(WP - RP);

    FULL            <= '1' when (OCCUPANCY >= FIFO_DEPTH) else '0';
    WREADY          <= (not FULL) or POP;
    PUSH            <= S_AXIS_TVALID and WREADY;                                -- 1 if a valid slave (input) AXI4-Stream transfer occurs
    
    S_AXIS_TREADY   <= WREADY;

    WRITE_pr : process(CLK)
        variable    ADDR    : NATURAL range 0 to FIFO_DEPTH - 1 := 0;
    begin   
        if rising_edge(CLK) then
            if (RST = '1') then
                WP          <= (others => '0');        
            elsif (PUSH = '1') then                                             -- If a valid slave (input) AXI4-Stream transfer occurs
                ADDR        := to_integer(resize(WP, P_WIDTH));       
                FIFO(ADDR)  <= S_AXIS_TDATA;                                    -- Write the input data into the FIFO at the current write pointer (WP) address
                WP          <= WP + 1;                                          -- Increment the write pointer (WP) to point to the next FIFO location
            end if;
        end if;
    end process;

    EMPTY           <= '1' when (OCCUPANCY = 0) else '0';
    POP             <= M_AXIS_TREADY and RVALID;                                -- 1 if a valid master (output) AXI4-Stream transfer occurs

    READ_pr : process(CLK)
        variable    ADDR    : NATURAL range 0 to FIFO_DEPTH - 1 := 0;
    begin
        if rising_edge(CLK) then
            if (RST = '1') then
                RP          <= (others => '0');
                RVALID      <= '0';
            else 
                ADDR        := to_integer(resize(RP, P_WIDTH));
                if (EMPTY = '0') then                                           -- if the FIFO is not empty
                    RVALID      <= '1';                                         -- sets RVALID high
                end if;
                if (POP = '1') then                                             -- If a valid master (output) AXI4-Stream transfer occurs
                    ADDR        := to_integer(resize(RP + 1, P_WIDTH));         -- Compute the address of the next FIFO location to read from
                    RP          <= RP + 1;                                      -- Increment the read pointer (RP) to point to the next FIFO location
                    if (OCCUPANCY = 1) then                                     -- If the fifo has only one word
                        RVALID      <= '0';                                     -- set RVALID low
                    end if;
                end if;
                RDATA       <= FIFO(ADDR);
            end if;
        end if;
    end process;

    M_AXIS_TVALID   <= RVALID;
    M_AXIS_TDATA    <= RDATA;

end RTL;


-- Title: AXI4-Stream Upsizer
-- Author: Simone Guglielmino
-- Version: 2.0.0
-- Date: 06.08.2026
-- Description: 
--      Utility to upsize an AXI4-Stream interface,
--      needs 1 + M_AXIS_WIDTH/S_AXIS_WIDTH clock 
--      cycles input-to-output latency

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4S_UPSIZER is
    Generic (
        S_AXIS_WIDTH    :       POSITIVE :=  8;
        M_AXIS_WIDTH    :       POSITIVE := 32
    );
    Port (
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    :   in  STD_LOGIC_VECTOR(S_AXIS_WIDTH - 1 downto 0);
        S_AXIS_TVALID   :   in  STD_LOGIC;
        S_AXIS_TREADY   :   out STD_LOGIC;

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    :   out STD_LOGIC_VECTOR(M_AXIS_WIDTH - 1 downto 0);
        M_AXIS_TVALID   :   out STD_LOGIC;
        M_AXIS_TREADY   :   in  STD_LOGIC
    );
end AXI4S_UPSIZER;

architecture RTL of AXI4S_UPSIZER is

    constant GEAR_RATIO : POSITIVE := M_AXIS_WIDTH / S_AXIS_WIDTH;

    signal PTR          : NATURAL range 0 to GEAR_RATIO - 1 := 0;

    type DATA_type is array (0 to GEAR_RATIO - 1) of STD_LOGIC_VECTOR(S_AXIS_WIDTH - 1 downto 0);
        signal DATA         : DATA_type := (others => (others => '0'));

    type STATE_type is (WAIT_DIN, SEND_DOUT);
        signal STATE        : STATE_type := WAIT_DIN;

begin

    assert S_AXIS_WIDTH mod 8 = 0
        report   "Input AXI4S width must be a multiple of 8"
        severity failure;

    assert M_AXIS_WIDTH mod 8 = 0
        report   "Output AXI4S width must be a multiple of 8"
        severity failure;

    assert M_AXIS_WIDTH mod S_AXIS_WIDTH = 0
        report   "Output AXI4S width must be a multiple of the input width"
        severity failure;

    process(CLK)
        begin  
            if rising_edge(CLK) then
                if (RST = '1') then
                    STATE   <= WAIT_DIN;
                    PTR     <= GEAR_RATIO - 1;
                else
                    case STATE is
                        when WAIT_DIN   =>
                            if (S_AXIS_TVALID = '1') then
                                DATA(PTR)   <= S_AXIS_TDATA;
                                if PTR > 0 then 
                                    PTR         <= PTR - 1;
                                else
                                    STATE       <= SEND_DOUT;
                                end if;
                            end if;
                        when SEND_DOUT  =>
                            if (M_AXIS_TREADY = '1') then
                                STATE       <= WAIT_DIN;
                                PTR         <= GEAR_RATIO - 1;
                            end if;
                    end case;
                end if;
            end if;
    end process;

    S_AXIS_TREADY   <= '1' when STATE = WAIT_DIN else '0';

    FLATTEN_gen : for i in 0 to GEAR_RATIO - 1 generate
        M_AXIS_TDATA((i + 1) * S_AXIS_WIDTH - 1 downto i * S_AXIS_WIDTH)  <= DATA(i);
    end generate;

    M_AXIS_TVALID   <= '1' when STATE = SEND_DOUT else '0';

end RTL;

-- Title: AXI4-Stream Downsizer
-- Author: Simone Guglielmino
-- Version: 2.0.0
-- Date: 06.08.2026
-- Description: 
--      Utility to downsize an AXI4-Stream interface,
--      needs 1 + S_AXIS_WIDTH/M_AXIS_WIDTH clock 
--      cycles input-to-output latency

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4S_DOWNSIZER is
    Generic (
        S_AXIS_WIDTH    :       POSITIVE := 32;
        M_AXIS_WIDTH    :       POSITIVE :=  8
    );
    Port (
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    :   in  STD_LOGIC_VECTOR(S_AXIS_WIDTH - 1 downto 0);
        S_AXIS_TVALID   :   in  STD_LOGIC;
        S_AXIS_TREADY   :   out STD_LOGIC;

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    :   out STD_LOGIC_VECTOR(M_AXIS_WIDTH - 1 downto 0);
        M_AXIS_TVALID   :   out STD_LOGIC;
        M_AXIS_TREADY   :   in  STD_LOGIC
    );
end AXI4S_DOWNSIZER;

architecture RTL of AXI4S_DOWNSIZER is

    constant GEAR_RATIO : POSITIVE := S_AXIS_WIDTH / M_AXIS_WIDTH;

    signal PTR          : NATURAL range 0 to GEAR_RATIO - 1 := 0;

    signal DATA         : STD_LOGIC_VECTOR(S_AXIS_WIDTH - 1 downto 0) := (others => '0');

    type STATE_type is (WAIT_DIN, SEND_DOUT);
        signal STATE        : STATE_type := WAIT_DIN;

begin

    assert S_AXIS_WIDTH mod 8 = 0
        report   "Input AXI4S width must be a multiple of 8"
        severity failure;

    assert M_AXIS_WIDTH mod 8 = 0
        report   "Output AXI4S width must be a multiple of 8"
        severity failure;

    assert S_AXIS_WIDTH mod M_AXIS_WIDTH = 0
        report   "Input AXI4S width must be a multiple of the output width"
        severity failure;

    process(CLK)
        begin   
            if rising_edge(CLK) then
                if (RST = '1') then
                    STATE   <= WAIT_DIN;
                    PTR     <= GEAR_RATIO - 1;
                else
                    case STATE is
                        when WAIT_DIN   =>
                            if (S_AXIS_TVALID = '1') then
                                STATE   <= SEND_DOUT;
                                DATA    <= S_AXIS_TDATA;
                                PTR     <= GEAR_RATIO - 1;
                            end if;
                        when SEND_DOUT  =>
                            if (M_AXIS_TREADY = '1') then
                                if PTR > 0 then
                                    PTR     <= PTR - 1;
                                else
                                    STATE   <= WAIT_DIN;
                                end if;
                            end if;
                    end case;
                end if;
            end if;
    end process;

    S_AXIS_TREADY   <= '1' when STATE = WAIT_DIN else '0';

    M_AXIS_TVALID   <= '1' when STATE = SEND_DOUT else '0';

    M_AXIS_TDATA    <= DATA((PTR + 1) * M_AXIS_WIDTH - 1 downto PTR * M_AXIS_WIDTH);

end RTL;

-- Title: AXI4-Stream Command Decode
-- Author: Simone Guglielmino
-- Version: 3.0.0
-- Date: 06.08.2026
-- Description: 
--      Utility that parses an AXI4-Stream for write/read commands.
--      The IP is designed to be used with an UART interface, where 
--      commands are sent as a stream of byte (MSB first).
--
--      Two commands are supported:
--      - Write command: ADDR(31) = '1'
--          - Two 4-byte words necessary for the issue, the first one
--            contains the command (31) and the address (30 downto 0), 
--            the second one contains the data to be written.
--      - Read command: ADDR(31) = '0'
--          - One 4-byte word necessary for the issue, it contains the
--            command (31 = '0') and the address (30 downto 0). The 
--            data is then sent back over the AXI4-Stream interface.
--       
--      The use of the MSB of the address to specify the command allows
--      to save one byte in the command stream, while sill allowing to 
--      address 2^31 bits of memory space (2GB), which are more than
--      enough for most applications.

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4S_DECODE is
    Port (
        --  GLOBAL SIGNAL
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    :   out STD_LOGIC_VECTOR(31 downto 0);
        M_AXIS_TVALID   :   out STD_LOGIC;
        M_AXIS_TREADY   :   in  STD_LOGIC;

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    :   in  STD_LOGIC_VECTOR(31 downto 0);
        S_AXIS_TVALID   :   in  STD_LOGIC;
        S_AXIS_TREADY   :   out STD_LOGIC;

        -- WRITE ISSUE
        WVALID          :   out STD_LOGIC   := '0';
        WREADY          :   in  STD_LOGIC   := '0';
        WADDR           :   out STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
        WDATA           :   out STD_LOGIC_VECTOR(31 downto 0) := (others => '0');

        -- READ ISSUE
        RAVALID         :   out STD_LOGIC   := '0';
        RAREADY         :   in  STD_LOGIC   := '0';
        RADDR           :   out STD_LOGIC_VECTOR(31 downto 0) := (others => '0');

        -- READ RESPONSE
        RDVALID         :   in  STD_LOGIC   := '0';
        RDREADY         :   out STD_LOGIC   := '0';
        RDATA           :   in  STD_LOGIC_VECTOR(31 downto 0) := (others => '0')

    );
end AXI4S_DECODE;

architecture RTL of AXI4S_DECODE is

    type STATE_type is (IDLE, DECODE, WAIT_WD, ISSUE_W, ISSUE_R, WAIT_RD, SEND_RD);
        signal STATE        : STATE_type;

    signal CMD_reg      : STD_LOGIC := '0';
    signal ADDR_reg     : STD_LOGIC_VECTOR(30 downto 0) := (others => '0');
    signal WDATA_reg    : STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
    signal RDATA_reg    : STD_LOGIC_VECTOR(31 downto 0) := (others => '0');

begin

    FSM_pr : process(CLK)
    begin
        if rising_edge(CLK) then
            if (RST = '1') then
                STATE       <= IDLE;
            else
                case STATE is
                    when IDLE       =>
                        if S_AXIS_TVALID = '1' then
                            CMD_reg     <= S_AXIS_TDATA(31);                    -- MSB specifies read (0) or write (1)
                            ADDR_reg    <= S_AXIS_TDATA(30 downto 0);           -- The remaining 31 bits specify the address
                            STATE       <= DECODE;
                        end if;
                    when DECODE     =>
                        if CMD_reg = '0' then                                   -- Read op
                            STATE       <= ISSUE_R;
                        else                                                    -- Write op
                            STATE       <= WAIT_WD;
                        end if;
                    when ISSUE_R    =>
                        if RAREADY = '1' then
                            STATE       <= WAIT_RD;
                        end if;
                    when WAIT_RD    =>
                        if RDVALID = '1' then
                            RDATA_reg   <= RDATA;
                            STATE       <= SEND_RD;
                        end if;
                    when SEND_RD    =>
                        if M_AXIS_TREADY = '1' then
                            STATE       <= IDLE;
                        end if;
                    when WAIT_WD    =>
                        if S_AXIS_TVALID = '1' then
                            WDATA_reg   <= S_AXIS_TDATA;
                            STATE       <= ISSUE_W;
                        end if;
                    when ISSUE_W    =>
                        if WREADY = '1' then
                            STATE       <= IDLE;
                        end if;
                end case;
            end if;    
        end if;
    end process;

    -- SLAVE AXIS CHANNEL (INPUT)
    S_AXIS_TREADY   <= '1' when (STATE = IDLE or STATE = WAIT_WD) else '0';
    
    -- MASTER AXIS CHANNEL (OUTPUT)
    M_AXIS_TDATA    <= RDATA_reg;
    M_AXIS_TVALID   <= '1' when STATE = SEND_RD else '0';  

    -- WRITE ISSUE
    WVALID          <= '1' when STATE = ISSUE_W else '0';
    WADDR           <= '0' & ADDR_reg;      
    WDATA           <= WDATA_reg;
    
    -- READ ISSUE
    RAVALID         <= '1' when STATE = ISSUE_R else '0'; 
    RADDR           <= '0' & ADDR_reg;          
    
    -- READ RESPONSE
    RDREADY         <= '1' when STATE = WAIT_RD else '0';   
    
end RTL;

-- Title: AXI4-Lite Write Master
-- Author: Simone Guglielmino
-- Version: 2.0.0
-- Date: 06.08.2026
-- Description: 
--      AXI4-Lite write master interface

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4L_WRITE is
    Port (
        --  GLOBAL SIGNAL
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- WRITE ISSUE INTERFACE
        VALID           :   in  STD_LOGIC   := '0';
        READY           :   out STD_LOGIC   := '0';
        ADDR            :   in  STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
        DATA            :   in  STD_LOGIC_VECTOR(31 downto 0) := (others => '0');

        --  WRITE ADDRESS CHANNEL
        AXI_AWADDR      :   out STD_LOGIC_VECTOR(31 downto 0) := (others => '1');
        AXI_AWVALID     :   out STD_LOGIC   := '0';
        AXI_AWREADY     :   in  STD_LOGIC   := '1';
        AXI_AWPROT      :   out STD_LOGIC_VECTOR(2 downto 0) := (others => '0');

        --  WRITE DATA CHANNEL
        AXI_WDATA       :   out STD_LOGIC_VECTOR(31 downto 0)   := (others => '1');
        AXI_WSTRB       :   out STD_LOGIC_VECTOR(3 downto 0)    := (others => '1');
        AXI_WVALID      :   out STD_LOGIC   := '0';
        AXI_WREADY      :   in  STD_LOGIC   := '1';

        --  WRITE RESPONSE CHANNEL
        AXI_BRESP       :   in  STD_LOGIC_VECTOR(1 downto 0) := (others => '0');
        AXI_BVALID      :   in  STD_LOGIC   := '0';
        AXI_BREADY      :   out STD_LOGIC   := '0'
    );
end AXI4L_WRITE;

architecture RTL of AXI4L_WRITE is

    type STATE_type is (IDLE, ISSUE, WAIT_AWR, WAIT_WR, WAIT_BRESP);
        signal STATE        : STATE_type;

    signal ADDR_reg     : STD_LOGIC_VECTOR(31 downto 0) := (others => '0') ;
    signal DATA_reg     : STD_LOGIC_VECTOR(31 downto 0) := (others => '0') ;
    signal RESP_reg     : STD_LOGIC_VECTOR( 1 downto 0) := (others => '0') ;

begin

    FSM_pr : process(CLK)
    begin
        if rising_edge(CLK) then
            if (RST = '1') then
                STATE       <= IDLE;
            else
                case STATE is
                    when IDLE       =>
                        if (VALID = '1') then
                            STATE       <= ISSUE;
                            ADDR_reg    <= ADDR;
                            DATA_reg    <= DATA;
                        end if;
                    when ISSUE      =>
                        if (AXI_AWREADY = '1' and AXI_WREADY = '1') then
                            STATE       <= WAIT_BRESP;
                        elsif (AXI_AWREADY = '0' and AXI_WREADY = '1') then
                            STATE       <= WAIT_AWR;
                        elsif (AXI_AWREADY = '1' and AXI_WREADY = '0') then
                            STATE       <= WAIT_WR;
                        end if;
                    when WAIT_AWR   =>
                        if (AXI_AWREADY = '1') then
                            STATE       <= WAIT_BRESP;
                        end if;
                    when WAIT_WR    =>
                        if (AXI_WREADY = '1') then
                            STATE       <= WAIT_BRESP;
                        end if;
                    when WAIT_BRESP =>
                        if (AXI_BVALID = '1') then
                            STATE       <= IDLE;
                            RESP_reg    <= AXI_BRESP;
                        end if;
                end case;
            end if;    
        end if;
    end process;

    -- WRITE ISSUE
    READY       <= '1' when STATE = IDLE else '0';

    -- AXI WRITE ADDRESS
    AXI_AWADDR  <= ADDR_reg;
    AXI_AWVALID <= '1' when (STATE = ISSUE or STATE = WAIT_AWR) else '0';
    AXI_AWPROT  <= (others => '0');
    
    -- AXI WRITE DATA
    AXI_WDATA   <= DATA_reg;
    AXI_WSTRB   <= (others => '1');
    AXI_WVALID  <= '1' when (STATE = ISSUE or STATE = WAIT_WR) else '0';

    -- AXI WRITE RESPONSE
    AXI_BREADY  <= '1' when STATE = WAIT_BRESP else '0';

end RTL;

-- Title: AXI4-Lite Read Master
-- Author: Simone Guglielmino
-- Version: 2.0.0
-- Date: 06.08.2026
-- Description: 
--      AXI4-Lite read master interface

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4L_READ is
    Port (
        --  GLOBAL SIGNAL
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- READ ISSUE INTERFACE
        AVALID          :   in  STD_LOGIC   := '0';
        AREADY          :   out STD_LOGIC   := '0';
        ADDR            :   in  STD_LOGIC_VECTOR(31 downto 0) := (others => '0');

        -- READ RESPONSE INTERFACE
        DVALID          :   out STD_LOGIC   := '0';
        DREADY          :   in  STD_LOGIC   := '0';
        DATA            :   out STD_LOGIC_VECTOR(31 downto 0) := (others => '0');

        --  READ ADDRESS CHANNEL
        AXI_ARADDR      :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_ARVALID     :   out STD_LOGIC   := '0';
        AXI_ARREADY     :   in  STD_LOGIC   := '1';
        AXI_ARPROT      :   out STD_LOGIC_VECTOR(2 downto 0) := (others => '0');

        --  READ DATA CHANNEL
        AXI_RDATA       :   in  STD_LOGIC_VECTOR(31 downto 0);
        AXI_RRESP       :   in  STD_LOGIC_VECTOR(1 downto 0);
        AXI_RVALID      :   in  STD_LOGIC   := '0';
        AXI_RREADY      :   out STD_LOGIC   := '0'
    );
end AXI4L_READ;

architecture RTL of AXI4L_READ is

    type STATE_type is (IDLE, ISSUE, WAIT_DV, RESP);
        signal STATE        : STATE_type;

    signal ADDR_reg     : STD_LOGIC_VECTOR(31 downto 0) := (others => '0') ;
    signal DATA_reg     : STD_LOGIC_VECTOR(31 downto 0) := (others => '0') ;
    signal RESP_reg     : STD_LOGIC_VECTOR( 1 downto 0) := (others => '0') ;

begin

    FSM_pr : process(CLK)
    begin
        if rising_edge(CLK) then
            if (RST = '1') then
                STATE       <= IDLE;
            else
                case STATE is
                    when IDLE       =>
                        if (AVALID = '1') then
                            STATE       <= ISSUE;
                            ADDR_reg    <= ADDR;
                        end if;
                    when ISSUE      =>
                        if AXI_ARREADY = '1' then
                            STATE       <= WAIT_DV;
                        end if;
                    when WAIT_DV    =>
                        if (AXI_RVALID = '1') then
                            STATE       <= RESP;
                            DATA_reg    <= AXI_RDATA;
                            RESP_reg    <= AXI_RRESP;
                        end if;
                    when RESP       =>
                        if (DREADY = '1') then
                            STATE       <= IDLE;
                        end if;
                end case;
            end if;    
        end if;
    end process;

    -- READ ISSUE
    AREADY      <= '1' when STATE = IDLE else '0';

    -- READ RESPONSE
    DATA        <= DATA_reg;
    DVALID      <= '1' when STATE = RESP else '0';

    -- AXI READ ADDRESS    
    AXI_ARADDR  <= ADDR_reg;
    AXI_ARVALID <= '1' when STATE = ISSUE else '0';
    AXI_ARPROT  <= (others => '0');

    -- AXI READ RESPONSE
    AXI_RREADY  <= '1' when STATE = WAIT_DV else '0';
        
end RTL;

-- Title: AXI4-Stream to AXI4-Lite Interface
-- Author: Simone Guglielmino
-- Version: 2.1.0
-- Date: 06.08.2026
-- Description: 
--      Utility to parse an AXI4-Stream to extract
--      read/write commands that are then issued 
--      over an AXI4-Lite interface.

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;

entity AXI4S_TO_AXI4L is
    Generic (
        FIFO_DEPTH_IN   :   POSITIVE := 8;
        FIFO_DEPTH_OUT  :   POSITIVE := 1024
    );
    Port (
        --  GLOBAL SIGNAL
        CLK             :   in  STD_LOGIC   := '0';
        RST             :   in  STD_LOGIC   := '0';

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    :   out STD_LOGIC_VECTOR(7 downto 0);
        M_AXIS_TVALID   :   out STD_LOGIC;
        M_AXIS_TREADY   :   in  STD_LOGIC;

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    :   in  STD_LOGIC_VECTOR(7 downto 0);
        S_AXIS_TVALID   :   in  STD_LOGIC;
        S_AXIS_TREADY   :   out STD_LOGIC;

        --  WRITE ADDRESS CHANNEL
        AXI_AWADDR      :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_AWVALID     :   out STD_LOGIC   := '0';
        AXI_AWREADY     :   in  STD_LOGIC   := '1';
        AXI_AWPROT      :   out STD_LOGIC_VECTOR(2 downto 0) := (others => '0');

        --  WRITE DATA CHANNEL
        AXI_WDATA       :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_WSTRB       :   out STD_LOGIC_VECTOR(3 downto 0);
        AXI_WVALID      :   out STD_LOGIC   := '0';
        AXI_WREADY      :   in  STD_LOGIC   := '1';

        --  WRITE RESPONSE CHANNEL
        AXI_BRESP       :   in  STD_LOGIC_VECTOR(1 downto 0);
        AXI_BVALID      :   in  STD_LOGIC   := '0';
        AXI_BREADY      :   out STD_LOGIC   := '0';

        --  READ ADDRESS CHANNEL
        AXI_ARADDR      :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_ARVALID     :   out STD_LOGIC   := '0';
        AXI_ARREADY     :   in  STD_LOGIC   := '1';
        AXI_ARPROT      :   out STD_LOGIC_VECTOR(2 downto 0) := (others => '0');

        --  READ DATA CHANNEL
        AXI_RDATA       :   in  STD_LOGIC_VECTOR(31 downto 0);
        AXI_RRESP       :   in  STD_LOGIC_VECTOR(1 downto 0);
        AXI_RVALID      :   in  STD_LOGIC   := '0';
        AXI_RREADY      :   out STD_LOGIC   := '0'
    );
end AXI4S_TO_AXI4L;

architecture RTL of AXI4S_TO_AXI4L is

    signal AXIS_IN_TDATA    : STD_LOGIC_VECTOR(7 downto 0);
    signal AXIS_IN_TVALID   : STD_LOGIC;
    signal AXIS_IN_TREADY   : STD_LOGIC;

    signal AXIS_8_32_TDATA  : STD_LOGIC_VECTOR(31 downto 0);
    signal AXIS_8_32_TVALID : STD_LOGIC;
    signal AXIS_8_32_TREADY : STD_LOGIC;

    signal AXIS_32_8_TDATA  : STD_LOGIC_VECTOR(31 downto 0);
    signal AXIS_32_8_TVALID : STD_LOGIC;
    signal AXIS_32_8_TREADY : STD_LOGIC;

    signal AXIS_OUT_TDATA   : STD_LOGIC_VECTOR(7 downto 0);
    signal AXIS_OUT_TVALID  : STD_LOGIC;
    signal AXIS_OUT_TREADY  : STD_LOGIC;

    signal WVALID           : STD_LOGIC;
    signal WREADY           : STD_LOGIC;
    signal WADDR            : STD_LOGIC_VECTOR(31 downto 0);
    signal WDATA            : STD_LOGIC_VECTOR(31 downto 0);

    signal RAVALID          : STD_LOGIC;
    signal RAREADY          : STD_LOGIC;
    signal RADDR            : STD_LOGIC_VECTOR(31 downto 0);

    signal RDVALID          : STD_LOGIC;
    signal RDREADY          : STD_LOGIC;
    signal RDATA            : STD_LOGIC_VECTOR(31 downto 0);

begin

    u_AXIS_INPUT_FIFO : entity work.AXI4S_FIFO
        generic map (
            FIFO_WIDTH      =>  8, 
            FIFO_DEPTH      =>  FIFO_DEPTH_IN
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            S_AXIS_TDATA    => S_AXIS_TDATA,
            S_AXIS_TVALID   => S_AXIS_TVALID,
            S_AXIS_TREADY   => S_AXIS_TREADY,

            M_AXIS_TDATA    => AXIS_IN_TDATA,
            M_AXIS_TVALID   => AXIS_IN_TVALID,
            M_AXIS_TREADY   => AXIS_IN_TREADY
        );

    u_AXIS_UPSIZER : entity work.AXI4S_UPSIZER
        generic map (
            S_AXIS_WIDTH    =>  8, 
            M_AXIS_WIDTH    => 32
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            S_AXIS_TDATA    => AXIS_IN_TDATA,
            S_AXIS_TVALID   => AXIS_IN_TVALID,
            S_AXIS_TREADY   => AXIS_IN_TREADY,

            M_AXIS_TDATA    => AXIS_8_32_TDATA,
            M_AXIS_TVALID   => AXIS_8_32_TVALID,
            M_AXIS_TREADY   => AXIS_8_32_TREADY
        );

    u_AXIS_DECODE : entity work.AXI4S_DECODE
        port map (
            CLK             => CLK,
            RST             => RST,

            M_AXIS_TDATA    => AXIS_32_8_TDATA,
            M_AXIS_TVALID   => AXIS_32_8_TVALID,
            M_AXIS_TREADY   => AXIS_32_8_TREADY,

            S_AXIS_TDATA    => AXIS_8_32_TDATA,
            S_AXIS_TVALID   => AXIS_8_32_TVALID,
            S_AXIS_TREADY   => AXIS_8_32_TREADY,

            WVALID          => WVALID,
            WREADY          => WREADY,
            WADDR           => WADDR,
            WDATA           => WDATA,

            RAVALID         => RAVALID,
            RAREADY         => RAREADY,
            RADDR           => RADDR,

            RDVALID         => RDVALID,
            RDREADY         => RDREADY,
            RDATA           => RDATA
        );

    u_AXIS_DOWNSIZER : entity work.AXI4S_DOWNSIZER
        generic map (
            S_AXIS_WIDTH    => 32, 
            M_AXIS_WIDTH    =>  8
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            S_AXIS_TDATA    => AXIS_32_8_TDATA,
            S_AXIS_TVALID   => AXIS_32_8_TVALID,
            S_AXIS_TREADY   => AXIS_32_8_TREADY,

            M_AXIS_TDATA    => AXIS_OUT_TDATA,
            M_AXIS_TVALID   => AXIS_OUT_TVALID,
            M_AXIS_TREADY   => AXIS_OUT_TREADY
        );

    u_AXIS_OUTPUT_FIFO : entity work.AXI4S_FIFO
        generic map (
            FIFO_WIDTH      =>  8, 
            FIFO_DEPTH      =>  FIFO_DEPTH_OUT
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            S_AXIS_TDATA    => AXIS_OUT_TDATA,
            S_AXIS_TVALID   => AXIS_OUT_TVALID,
            S_AXIS_TREADY   => AXIS_OUT_TREADY,

            M_AXIS_TDATA    => M_AXIS_TDATA,
            M_AXIS_TVALID   => M_AXIS_TVALID,
            M_AXIS_TREADY   => M_AXIS_TREADY
        );

    u_AXIL_WRITE : entity work.AXI4L_WRITE
        port map (
            CLK             => CLK,
            RST             => RST,

            VALID           => WVALID,
            READY           => WREADY,
            ADDR            => WADDR,
            DATA            => WDATA,

            AXI_AWADDR      => AXI_AWADDR,
            AXI_AWVALID     => AXI_AWVALID,
            AXI_AWREADY     => AXI_AWREADY,
            AXI_AWPROT      => AXI_AWPROT,

            AXI_WDATA       => AXI_WDATA,
            AXI_WSTRB       => AXI_WSTRB,
            AXI_WVALID      => AXI_WVALID,
            AXI_WREADY      => AXI_WREADY,

            AXI_BRESP       => AXI_BRESP,
            AXI_BVALID      => AXI_BVALID,
            AXI_BREADY      => AXI_BREADY
        );

    u_AXIL_READ : entity work.AXI4L_READ
        port map (
            CLK             => CLK,
            RST             => RST,

            AVALID          => RAVALID,
            AREADY          => RAREADY,
            ADDR            => RADDR,

            DVALID          => RDVALID,
            DREADY          => RDREADY,
            DATA            => RDATA,

            AXI_ARADDR      => AXI_ARADDR,
            AXI_ARVALID     => AXI_ARVALID,
            AXI_ARREADY     => AXI_ARREADY,
            AXI_ARPROT      => AXI_ARPROT,

            AXI_RDATA       => AXI_RDATA,
            AXI_RRESP       => AXI_RRESP,
            AXI_RVALID      => AXI_RVALID,
            AXI_RREADY      => AXI_RREADY
        );

end RTL;

-- Released AXI4L_GPIO from fpga-utilities v0.3.0, unmodified.
-- Title: AXI4-Lite General Purpose Input-Output (GPIO)
-- Author: Simone Guglielmino
-- Version: 1.1.0
-- Date: 13.11.2026
-- Description: 
--      AXI4-Lite GPIO interface with a 4 kB address space.

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity AXI4L_GPIO is
    Generic (
        GPIO_WIDTH      :       POSITIVE := 8
    );
    Port (
        --  GLOBAL SIGNAL
        AXI_ACLK        :   in  STD_LOGIC   := '0';
        AXI_ARESETN     :   in  STD_LOGIC   := '1';

        --  WRITE ADDRESS CHANNEL
        AXI_AWADDR      :   in  STD_LOGIC_VECTOR(11 downto 0);  -- 4 kB address space
        AXI_AWVALID     :   in  STD_LOGIC   := '0';
        AXI_AWREADY     :   out STD_LOGIC   := '1';

        --  WRITE DATA CHANNEL
        AXI_WDATA       :   in  STD_LOGIC_VECTOR(31 downto 0);
        AXI_WVALID      :   in  STD_LOGIC   := '0';
        AXI_WREADY      :   out STD_LOGIC   := '1';

        --  WRITE RESPONSE CHANNEL
        AXI_BRESP       :   out STD_LOGIC_VECTOR(1 downto 0);
        AXI_BVALID      :   out STD_LOGIC   := '0';
        AXI_BREADY      :   in  STD_LOGIC   := '0';

        --  READ ADDRESS CHANNEL
        AXI_ARADDR      :   in  STD_LOGIC_VECTOR(11 downto 0);  -- 4 kB address space
        AXI_ARVALID     :   in  STD_LOGIC   := '0';
        AXI_ARREADY     :   out STD_LOGIC   := '1';

        --  READ DATA CHANNEL
        AXI_RDATA       :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_RRESP       :   out STD_LOGIC_VECTOR(1 downto 0);
        AXI_RVALID      :   out STD_LOGIC   := '0';
        AXI_RREADY      :   in  STD_LOGIC   := '0';

        -- CTRL
        GPIO_I          :   in  STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0);
        GPIO_O          :   out STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0);
        GPIO_E          :   out STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0)
    );
end AXI4L_GPIO;

architecture RTL of AXI4L_GPIO is
    
    signal MODE     : STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0) := (others => '0'); -- 1: Input, 0: Output
    signal OREG     : STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0) := (others => '0'); -- Output register
    signal IREG     : STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0) := (others => '0'); -- Input register

    type AXI_WRITE_STATE_type is (wait_W_AW, wait_W, wait_AW, op, wait_B);
        signal WSTATE   : AXI_WRITE_STATE_type := wait_W_AW;

    --  WRITE ADDRESS CHANNEL
    signal  AWADDR  : STD_LOGIC_VECTOR(11 downto 0);

    --  WRITE DATA CHANNEL
    signal  WDATA   : STD_LOGIC_VECTOR(GPIO_WIDTH - 1 downto 0);

    type AXI_READ_STATE_type is (wait_AR, op, wait_R);
        signal RSTATE   : AXI_READ_STATE_type := wait_AR;

    --  READ ADDRESS CHANNEL        
    signal  ARADDR  : STD_LOGIC_VECTOR(11 downto 0);

begin

    assert GPIO_WIDTH <= 32 
        report "GPIO_WIDTH must be less than or equal to 32"
        severity failure;

    GPIO_pr : process (AXI_ACLK)
    begin
        if rising_edge(AXI_ACLK) then
            if (AXI_ARESETN = '0') then
                GPIO_O  <= (others => '0');
                GPIO_E  <= (others => '1');
                IREG    <= (others => '0');
            else
                IREG    <= GPIO_I;
                GPIO_O  <= OREG;
                GPIO_E  <= MODE;
            end if;
        end if;
    end process;
    
    -- AXI4-Lite WRITE CHANNEL
    WRITE_pr : process (AXI_ACLK)
    begin
        if rising_edge(AXI_ACLK) then
            if (AXI_ARESETN = '0') then
                WSTATE      <= wait_W_AW;
                MODE        <= (others => '1');
                OREG        <= (others => '0');
            else
                case WSTATE is
                    when wait_W_AW  =>
                        AWADDR      <= AXI_AWADDR;
                        WDATA       <= AXI_WDATA(GPIO_WIDTH - 1 downto 0);
                        if (AXI_AWVALID = '1' and AXI_WVALID = '1') then
                            WSTATE      <= op;
                        elsif (AXI_AWVALID = '1' and AXI_WVALID = '0') then
                            WSTATE      <= wait_W;
                        elsif (AXI_AWVALID = '0' and AXI_WVALID = '1') then
                            WSTATE      <= wait_AW;
                        end if;
                    when wait_AW    =>
                        AWADDR      <= AXI_AWADDR;
                        if (AXI_AWVALID = '1') then
                            WSTATE      <= op;
                        end if;                                        
                    when wait_W     =>
                        WDATA       <= AXI_WDATA(GPIO_WIDTH - 1 downto 0);
                        if (AXI_WVALID = '1') then
                            WSTATE      <= op;
                        end if;    
                    when op         =>
                        case AWADDR is
                            when x"000"    =>
                                null; -- Read only register
                            when x"004"    =>
                                MODE        <= WDATA;
                            when x"008"    =>
                                OREG        <= WDATA;
                            when x"00C"    =>
                                null; -- Read only register
                            when others         =>
                                null;
                        end case;
                        WSTATE      <= wait_B;
                    when wait_B     =>
                        if AXI_BREADY = '1' then                          
                            WSTATE     <= wait_W_AW;
                        end if;
                end case;
            end if;
        end if;
    end process;
    
    AXI_AWREADY <= '1' when (WSTATE = wait_W_AW or WSTATE = wait_AW) else '0';
    AXI_WREADY  <= '1' when (WSTATE = wait_W_AW or WSTATE = wait_W) else '0';
    AXI_BRESP   <= "00";
    AXI_BVALID  <= '1' when (WSTATE = wait_B) else '0';
    
    -- AXI4-Lite READ CHANNEL
    READ_pr : process (AXI_ACLK)
    begin
        if rising_edge(AXI_ACLK) then
            if (AXI_ARESETN = '0') then
                RSTATE<= wait_AR;
            else
                case RSTATE is
                    when wait_AR    =>
                        ARADDR      <= AXI_ARADDR;
                        if (AXI_ARVALID = '1') then
                            RSTATE      <= op;
                        end if;         
                    when op         =>
                        case ARADDR is
                            when x"000"    =>
                                AXI_RDATA   <= std_logic_vector(to_unsigned(GPIO_WIDTH, 32));
                            when x"004"    =>
                                AXI_RDATA   <= (31 downto GPIO_WIDTH => '0') & MODE;
                            when x"008"    =>
                                AXI_RDATA   <= (31 downto GPIO_WIDTH => '0') & OREG;
                            when x"00C"    =>
                                AXI_RDATA   <= (31 downto GPIO_WIDTH => '0') & IREG;
                            when others    =>
                                AXI_RDATA   <= (others => '0');
                        end case;
                        RSTATE      <= wait_R;
                    when wait_R     =>
                        if (AXI_RREADY = '1') then
                            RSTATE  <= wait_AR;
                        end if;
                end case;
            end if;
        end if;
    end process;

    AXI_ARREADY <= '1' when (RSTATE = wait_AR) else '0';
    AXI_RRESP   <= "00";
    AXI_RVALID  <= '1' when (RSTATE = wait_R) else '0';

end RTL;

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

-- Local integration: released bridge between the existing UART RX and TX.
entity UART_AXI4L is
    generic (
        UART_CLK_HZ : positive := 2_000_000;
        SYS_CLK_HZ : positive := 32_000_000;
        FIFO_DEPTH_IN : positive := 8;
        FIFO_DEPTH_OUT : positive := 8
    );
    port (
        CLK : in std_logic;
        RST : in std_logic;
        UART_RX : in std_logic;
        UART_TX : out std_logic;
        --  WRITE ADDRESS CHANNEL
        AXI_AWADDR      :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_AWVALID     :   out STD_LOGIC   := '0';
        AXI_AWREADY     :   in  STD_LOGIC   := '1';
        AXI_AWPROT      :   out STD_LOGIC_VECTOR(2 downto 0) := (others => '0');

        --  WRITE DATA CHANNEL
        AXI_WDATA       :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_WSTRB       :   out STD_LOGIC_VECTOR(3 downto 0);
        AXI_WVALID      :   out STD_LOGIC   := '0';
        AXI_WREADY      :   in  STD_LOGIC   := '1';

        --  WRITE RESPONSE CHANNEL
        AXI_BRESP       :   in  STD_LOGIC_VECTOR(1 downto 0);
        AXI_BVALID      :   in  STD_LOGIC   := '0';
        AXI_BREADY      :   out STD_LOGIC   := '0';

        --  READ ADDRESS CHANNEL
        AXI_ARADDR      :   out STD_LOGIC_VECTOR(31 downto 0);
        AXI_ARVALID     :   out STD_LOGIC   := '0';
        AXI_ARREADY     :   in  STD_LOGIC   := '1';
        AXI_ARPROT      :   out STD_LOGIC_VECTOR(2 downto 0) := (others => '0');

        --  READ DATA CHANNEL
        AXI_RDATA       :   in  STD_LOGIC_VECTOR(31 downto 0);
        AXI_RRESP       :   in  STD_LOGIC_VECTOR(1 downto 0);
        AXI_RVALID      :   in  STD_LOGIC   := '0';
        AXI_RREADY      :   out STD_LOGIC   := '0'
    );
end entity;

architecture RTL of UART_AXI4L is
    signal rx_data, tx_data : std_logic_vector(7 downto 0);
    signal rx_valid, rx_ready, tx_valid, tx_ready : std_logic;
begin
    u_UART_RX : entity work.UART_RX_TO_AXI4S
        generic map (UART_CLK_HZ => UART_CLK_HZ, SYS_CLK_HZ => SYS_CLK_HZ)
        port map (
            CLK => CLK, RST => RST, UART_RX => UART_RX,
            M_AXIS_TDATA => rx_data, M_AXIS_TVALID => rx_valid,
            M_AXIS_TREADY => rx_ready
        );

    u_AXIS_TO_AXIL : entity work.AXI4S_TO_AXI4L
        generic map (FIFO_DEPTH_IN => FIFO_DEPTH_IN, FIFO_DEPTH_OUT => FIFO_DEPTH_OUT)
        port map (
            CLK => CLK, RST => RST,
            S_AXIS_TDATA => rx_data, S_AXIS_TVALID => rx_valid,
            S_AXIS_TREADY => rx_ready,
            M_AXIS_TDATA => tx_data, M_AXIS_TVALID => tx_valid,
            M_AXIS_TREADY => tx_ready,
            AXI_AWADDR => AXI_AWADDR,
            AXI_AWVALID => AXI_AWVALID,
            AXI_AWREADY => AXI_AWREADY,
            AXI_AWPROT => AXI_AWPROT,
            AXI_WDATA => AXI_WDATA,
            AXI_WSTRB => AXI_WSTRB,
            AXI_WVALID => AXI_WVALID,
            AXI_WREADY => AXI_WREADY,
            AXI_BRESP => AXI_BRESP,
            AXI_BVALID => AXI_BVALID,
            AXI_BREADY => AXI_BREADY,
            AXI_ARADDR => AXI_ARADDR,
            AXI_ARVALID => AXI_ARVALID,
            AXI_ARREADY => AXI_ARREADY,
            AXI_ARPROT => AXI_ARPROT,
            AXI_RDATA => AXI_RDATA,
            AXI_RRESP => AXI_RRESP,
            AXI_RVALID => AXI_RVALID,
            AXI_RREADY => AXI_RREADY
        );

    u_UART_TX : entity work.AXI4S_TO_UART_TX
        generic map (UART_CLK_HZ => UART_CLK_HZ, SYS_CLK_HZ => SYS_CLK_HZ)
        port map (
            CLK => CLK, RST => RST, UART_TX => UART_TX,
            S_AXIS_TDATA => tx_data, S_AXIS_TVALID => tx_valid,
            S_AXIS_TREADY => tx_ready
        );
end architecture;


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
    signal AXI_AWADDR : STD_LOGIC_VECTOR(31 downto 0);
    signal AXI_AWVALID : STD_LOGIC;
    signal AXI_AWREADY : STD_LOGIC;
    signal AXI_WDATA : STD_LOGIC_VECTOR(31 downto 0);
    signal AXI_WVALID : STD_LOGIC;
    signal AXI_WREADY : STD_LOGIC;
    signal AXI_BRESP : STD_LOGIC_VECTOR(1 downto 0);
    signal AXI_BVALID : STD_LOGIC;
    signal AXI_BREADY : STD_LOGIC;
    signal AXI_ARADDR : STD_LOGIC_VECTOR(31 downto 0);
    signal AXI_ARVALID : STD_LOGIC;
    signal AXI_ARREADY : STD_LOGIC;
    signal AXI_RDATA : STD_LOGIC_VECTOR(31 downto 0);
    signal AXI_RRESP : STD_LOGIC_VECTOR(1 downto 0);
    signal AXI_RVALID : STD_LOGIC;
    signal AXI_RREADY : STD_LOGIC;
    signal gpio_input_meta, gpio_input_sync : std_logic_vector(7 downto 0);
    signal gpio_input_enable : std_logic_vector(7 downto 0);
begin
    uo_out(7 downto 1) <= (others => '0');
    -- The released GPIO uses 1=input; Tiny Tapeout uses 1=output.
    uio_oe <= not gpio_input_enable;
    -- ena is advisory; the design runs continuously while clk is supplied.

    -- Two sampling stages before the GPIO's own input register.
    process(clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                gpio_input_meta <= (others => '0');
                gpio_input_sync <= (others => '0');
            else
                gpio_input_meta <= uio_in;
                gpio_input_sync <= gpio_input_meta;
            end if;
        end if;
    end process;

    u_UART_BRIDGE : entity work.UART_AXI4L
        generic map (UART_CLK_HZ => UART_CLK_HZ, SYS_CLK_HZ => SYS_CLK_HZ)
        port map (
            CLK => clk, RST => not rst_n,
            UART_RX => ui_in(0), UART_TX => uo_out(0),
            AXI_AWADDR => AXI_AWADDR,
            AXI_AWVALID => AXI_AWVALID,
            AXI_AWREADY => AXI_AWREADY,
            AXI_AWPROT => open,
            AXI_WDATA => AXI_WDATA,
            AXI_WSTRB => open,
            AXI_WVALID => AXI_WVALID,
            AXI_WREADY => AXI_WREADY,
            AXI_BRESP => AXI_BRESP,
            AXI_BVALID => AXI_BVALID,
            AXI_BREADY => AXI_BREADY,
            AXI_ARADDR => AXI_ARADDR,
            AXI_ARVALID => AXI_ARVALID,
            AXI_ARREADY => AXI_ARREADY,
            AXI_ARPROT => open,
            AXI_RDATA => AXI_RDATA,
            AXI_RRESP => AXI_RRESP,
            AXI_RVALID => AXI_RVALID,
            AXI_RREADY => AXI_RREADY
        );

    u_GPIO : entity work.AXI4L_GPIO
        generic map (GPIO_WIDTH => 8)
        port map (
            AXI_ACLK => clk, AXI_ARESETN => rst_n,
            AXI_AWADDR => AXI_AWADDR(11 downto 0),
            AXI_AWVALID => AXI_AWVALID, AXI_AWREADY => AXI_AWREADY,
            AXI_WDATA => AXI_WDATA, AXI_WVALID => AXI_WVALID,
            AXI_WREADY => AXI_WREADY,
            AXI_BRESP => AXI_BRESP, AXI_BVALID => AXI_BVALID,
            AXI_BREADY => AXI_BREADY,
            AXI_ARADDR => AXI_ARADDR(11 downto 0),
            AXI_ARVALID => AXI_ARVALID, AXI_ARREADY => AXI_ARREADY,
            AXI_RDATA => AXI_RDATA, AXI_RRESP => AXI_RRESP,
            AXI_RVALID => AXI_RVALID, AXI_RREADY => AXI_RREADY,
            GPIO_I => gpio_input_sync, GPIO_O => uio_out,
            GPIO_E => gpio_input_enable
        );
end architecture;
