library ieee;
use ieee.std_logic_1164.all;

-- Exercise the Tiny Tapeout pin wrapper and independent core handshakes.
entity tb is
end entity;

architecture sim of tb is
    signal clk, rst : std_logic := '0';
    signal uart_rx : std_logic := '1';
    signal uart_tx : std_logic;
    signal ena : std_logic := '1';
    signal unused_ui : std_logic_vector(6 downto 0) := (others => '0');
    signal ui_in, uo_out, uio_out, uio_oe : std_logic_vector(7 downto 0);
    signal uio_in : std_logic_vector(7 downto 0) := (others => '0');
    signal rst_n : std_logic;

    -- Independent cores expose handshakes for protocol and backpressure tests.
    signal tx_data : std_logic_vector(7 downto 0) := (others => '0');
    signal tx_valid : std_logic := '0';
    signal tx_ready, tx_serial : std_logic;
    signal rx_serial : std_logic := '1';
    signal rx_data : std_logic_vector(7 downto 0);
    signal rx_valid : std_logic;
    signal rx_ready : std_logic := '1';
    signal bridge_rx : std_logic := '1';
    signal bridge_tx : std_logic;
    signal axi_awaddr : STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
    signal axi_awvalid : STD_LOGIC := '0';
    signal axi_awready : STD_LOGIC := '0';
    signal axi_awprot : STD_LOGIC_VECTOR(2 downto 0) := (others => '0');
    signal axi_wdata : STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
    signal axi_wstrb : STD_LOGIC_VECTOR(3 downto 0) := (others => '0');
    signal axi_wvalid : STD_LOGIC := '0';
    signal axi_wready : STD_LOGIC := '0';
    signal axi_bresp : STD_LOGIC_VECTOR(1 downto 0) := (others => '0');
    signal axi_bvalid : STD_LOGIC := '0';
    signal axi_bready : STD_LOGIC := '0';
    signal axi_araddr : STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
    signal axi_arvalid : STD_LOGIC := '0';
    signal axi_arready : STD_LOGIC := '0';
    signal axi_arprot : STD_LOGIC_VECTOR(2 downto 0) := (others => '0');
    signal axi_rdata : STD_LOGIC_VECTOR(31 downto 0) := (others => '0');
    signal axi_rresp : STD_LOGIC_VECTOR(1 downto 0) := (others => '0');
    signal axi_rvalid : STD_LOGIC := '0';
    signal axi_rready : STD_LOGIC := '0';
begin
    ui_in <= unused_ui(6 downto 1) & uart_rx & unused_ui(0);
    rst_n <= not rst;
    uart_tx <= uo_out(0);

    user_project : entity work.tt_um_simgug
        generic map (UART_CLK_HZ => 2_000_000, SYS_CLK_HZ => 32_000_000)
        port map (
            ui_in => ui_in, uo_out => uo_out, uio_in => uio_in,
            uio_out => uio_out, uio_oe => uio_oe,
            ena => ena, clk => clk, rst_n => rst_n
        );

    tx_core : entity work.AXI4S_TO_UART_TX
        generic map (UART_CLK_HZ => 2_000_000, SYS_CLK_HZ => 32_000_000)
        port map (
            CLK => clk, RST => rst, UART_TX => tx_serial,
            S_AXIS_TDATA => tx_data, S_AXIS_TVALID => tx_valid,
            S_AXIS_TREADY => tx_ready
        );

    rx_core : entity work.UART_RX_TO_AXI4S
        generic map (UART_CLK_HZ => 2_000_000, SYS_CLK_HZ => 32_000_000)
        port map (
            CLK => clk, RST => rst, UART_RX => rx_serial,
            M_AXIS_TDATA => rx_data, M_AXIS_TVALID => rx_valid,
            M_AXIS_TREADY => rx_ready
        );

    -- Same chain as production, with an AXI4-Lite target supplied only by cocotb.
    bridge_project : entity work.UART_AXI4L
        generic map (UART_CLK_HZ => 2_000_000, SYS_CLK_HZ => 32_000_000)
        port map (
            CLK => clk, RST => rst, UART_RX => bridge_rx, UART_TX => bridge_tx,
            AXI_AWADDR => axi_awaddr,
            AXI_AWVALID => axi_awvalid,
            AXI_AWREADY => axi_awready,
            AXI_AWPROT => axi_awprot,
            AXI_WDATA => axi_wdata,
            AXI_WSTRB => axi_wstrb,
            AXI_WVALID => axi_wvalid,
            AXI_WREADY => axi_wready,
            AXI_BRESP => axi_bresp,
            AXI_BVALID => axi_bvalid,
            AXI_BREADY => axi_bready,
            AXI_ARADDR => axi_araddr,
            AXI_ARVALID => axi_arvalid,
            AXI_ARREADY => axi_arready,
            AXI_ARPROT => axi_arprot,
            AXI_RDATA => axi_rdata,
            AXI_RRESP => axi_rresp,
            AXI_RVALID => axi_rvalid,
            AXI_RREADY => axi_rready
        );
end architecture;
