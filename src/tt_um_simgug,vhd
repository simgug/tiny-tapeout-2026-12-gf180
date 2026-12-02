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
        RST             : in  STD_LOGIC := '0';
        CLK             : in  STD_LOGIC := '0';

        -- UART
        UART_RX         : in  STD_LOGIC := '0';
        UART_TX         : out STD_LOGIC := '0';
    );
end tt_um_simgug;

architecture RTL of tt_um_simgug is

    signal TDATA        : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal TVALID       : STD_LOGIC := '0';
    signal TREADY       : STD_LOGIC := '0';

begin

    u_UART_RX : entity work.UART_RX_TO_AXI4S
        generic map (
            UART_CLK_HZ     => UART_CLK_HZ,
            SYS_CLK_HZ      => SYS_CLK_HZ
        )
        port map (
            RST             => RST,
            CLK             => CLK,

            UART_RX         => UART_RX,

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

            UART_TX         => UART_TX,

            S_AXIS_TDATA    => TDATA,
            S_AXIS_TVALID   => TVALID,
            S_AXIS_TREADY   => TREADY
        );

end RTL;
