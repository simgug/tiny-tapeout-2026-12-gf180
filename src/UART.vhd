-- Title: UART
-- Author: Simone Guglielmino
-- Version: 1.2.0
-- Date: 08.08.2026
-- Description:
--      Wraps a UART RX and TX in a single entity
--      together with a TX and an RX FIFO

library IEEE;
    use IEEE.STD_LOGIC_1164.ALL;
    use IEEE.NUMERIC_STD.ALL;
    use IEEE.MATH_REAL.ALL;

entity tt_um_uart_simgug is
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

        -- SLAVE AXIS CHANNEL
        S_AXIS_TDATA    : in  STD_LOGIC_VECTOR(7 downto 0);
        S_AXIS_TVALID   : in  STD_LOGIC;
        S_AXIS_TREADY   : out STD_LOGIC;

        -- MASTER AXIS CHANNEL
        M_AXIS_TDATA    : out STD_LOGIC_VECTOR(7 downto 0);
        M_AXIS_TVALID   : out STD_LOGIC;
        M_AXIS_TREADY   : in  STD_LOGIC
    );
end tt_um_uart_simgug;

architecture RTL of tt_um_uart_simgug is

    signal RX_TDATA     : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal RX_TVALID    : STD_LOGIC := '0';
    signal RX_TREADY    : STD_LOGIC := '0';

    signal TX_TDATA     : STD_LOGIC_VECTOR(7 downto 0) := (others => '0');
    signal TX_TVALID    : STD_LOGIC := '0';
    signal TX_TREADY    : STD_LOGIC := '0';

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

            M_AXIS_TDATA    => RX_TDATA,
            M_AXIS_TVALID   => RX_TVALID,
            M_AXIS_TREADY   => RX_TREADY
        );

    u_RX_FIFO : entity work.AXI4S_FIFO
        generic map (
            FIFO_WIDTH      => 8,
            FIFO_DEPTH      => 2048
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            S_AXIS_TDATA    => RX_TDATA,
            S_AXIS_TVALID   => RX_TVALID,
            S_AXIS_TREADY   => RX_TREADY,

            M_AXIS_TDATA    => M_AXIS_TDATA,
            M_AXIS_TVALID   => M_AXIS_TVALID,
            M_AXIS_TREADY   => M_AXIS_TREADY
        );

    u_TX_FIFO : entity work.AXI4S_FIFO
        generic map (
            FIFO_WIDTH      => 8,
            FIFO_DEPTH      => 2048
        )
        port map (
            CLK             => CLK,
            RST             => RST,

            S_AXIS_TDATA    => S_AXIS_TDATA,
            S_AXIS_TVALID   => S_AXIS_TVALID,
            S_AXIS_TREADY   => S_AXIS_TREADY,

            M_AXIS_TDATA    => TX_TDATA,
            M_AXIS_TVALID   => TX_TVALID,
            M_AXIS_TREADY   => TX_TREADY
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

            S_AXIS_TDATA    => TX_TDATA,
            S_AXIS_TVALID   => TX_TVALID,
            S_AXIS_TREADY   => TX_TREADY
        );

end RTL;
