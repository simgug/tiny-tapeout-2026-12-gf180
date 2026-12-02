# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

"""Check UART cores, bridge transactions, and the connected GPIO chip top."""

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, ReadOnly, RisingEdge, Timer, with_timeout

CLOCK_PS = 31_250  # 32 MHz, represented exactly at picosecond resolution.
CLOCKS_PER_BIT = 16
BIT_PS = CLOCK_PS * CLOCKS_PER_BIT  # 2 Mbaud.
PIN_ONLY = os.environ.get("GATES") == "yes"


async def reset(dut):
    await FallingEdge(dut.clk)
    dut.rst.value = 1
    dut.uart_rx.value = 1
    dut.ena.value = 1
    dut.unused_ui.value = 0
    dut.uio_in.value = 0
    if not PIN_ONLY:
        dut.bridge_rx.value = 1
        for name in ['axi_awready', 'axi_wready', 'axi_bvalid', 'axi_bresp',
                     'axi_arready', 'axi_rvalid', 'axi_rdata', 'axi_rresp']:
            getattr(dut, name).value = 0
        dut.rx_serial.value = 1
        dut.rx_ready.value = 1
        dut.tx_valid.value = 0
        dut.tx_data.value = 0
    await ClockCycles(dut.clk, 4)
    await FallingEdge(dut.clk)
    dut.rst.value = 0
    await ClockCycles(dut.clk, 4)
    await FallingEdge(dut.clk)


async def setup(dut):
    cocotb.start_soon(Clock(dut.clk, CLOCK_PS, unit="ps").start())
    await reset(dut)


async def send_frame(line, value, stop=1):
    for level in [0, *((value >> bit) & 1 for bit in range(8)), stop]:
        line.value = level
        await Timer(BIT_PS, unit="ps")
    line.value = 1


async def check_frame(line, value, timeout_us=12):
    await with_timeout(FallingEdge(line), timeout_us, "us")
    # Check every system-clock interval, including start and stop bit widths.
    await Timer(CLOCK_PS // 4, unit="ps")
    for bit, expected in enumerate([0, *((value >> bit) & 1 for bit in range(8)), 1]):
        for tick in range(CLOCKS_PER_BIT):
            assert int(line.value) == expected, (
                f"byte 0x{value:02x}, frame bit {bit}, tick {tick}: "
                f"expected {expected}, got {line.value}"
            )
            await Timer(CLOCK_PS, unit="ps")


async def check_frames(line, values, timeout_us=12):
    for value in values:
        await check_frame(line, value, timeout_us=timeout_us)


async def queue_tx(dut, value):
    # Drive before the accepting edge; hold data/valid until ready is asserted.
    for _ in range(12 * CLOCKS_PER_BIT):
        await FallingEdge(dut.clk)
        if int(dut.tx_ready.value):
            break
    else:
        raise AssertionError("TX did not become ready")
    dut.tx_data.value = value
    dut.tx_valid.value = 1
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.tx_valid.value = 0


async def check_rx(dut, values):
    for value in values:
        await with_timeout(RisingEdge(dut.rx_valid), 12, "us")
        await ReadOnly()
        assert int(dut.rx_data.value) == value, f"RX expected 0x{value:02x}"


async def assert_idle(dut, cycles=12 * CLOCKS_PER_BIT):
    for _ in range(cycles):
        await RisingEdge(dut.clk)
        await ReadOnly()
        assert int(dut.uart_tx.value) == 1
        assert int(dut.uo_out.value) & 0xFE == 0
        assert int(dut.uio_out.value) == 0
        assert int(dut.uio_oe.value) == 0
        if not PIN_ONLY:
            assert int(dut.bridge_tx.value) == 1
            assert int(dut.tx_serial.value) == 1
            assert int(dut.rx_valid.value) == 0
    await FallingEdge(dut.clk)


@cocotb.test()
async def reset_and_idle(dut):
    await setup(dut)
    if not PIN_ONLY:
        assert int(dut.tx_ready.value) == 1
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def tx_all_bytes(dut):
    await setup(dut)
    monitor = cocotb.start_soon(check_frames(dut.tx_serial, range(256)))
    for value in range(256):
        await queue_tx(dut, value)
    await monitor
    await ClockCycles(dut.clk, 4)
    await FallingEdge(dut.clk)
    assert int(dut.tx_ready.value) == 1
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def rx_all_bytes_back_to_back(dut):
    await setup(dut)
    monitor = cocotb.start_soon(check_rx(dut, range(256)))
    # Offset the serial stimulus from the system clock to exercise synchronization.
    await Timer(5_000, unit="ps")
    for value in range(256):
        await send_frame(dut.rx_serial, value)
    await monitor
    await assert_idle(dut)


async def assert_uart_idle(dut, cycles):
    for _ in range(cycles):
        await RisingEdge(dut.clk)
        await ReadOnly()
        assert int(dut.uart_tx.value) == 1, "writes must not produce UART acknowledgments"


async def write_gpio(dut, address, value):
    command = (0x80000000 | address).to_bytes(4, "big") + value.to_bytes(4, "big")
    no_ack = cocotb.start_soon(assert_uart_idle(dut, 8 * 10 * CLOCKS_PER_BIT + 48))
    for byte in command:
        await send_frame(dut.uart_rx, byte)
    # This fixed GPIO target has no external stalls; allow its registered updates.
    await no_ack
    await FallingEdge(dut.clk)


async def read_gpio(dut, address, expected):
    response = cocotb.start_soon(check_frames(dut.uart_tx, expected.to_bytes(4, "big"), timeout_us=50))
    for byte in address.to_bytes(4, "big"):
        await send_frame(dut.uart_rx, byte)
    await response


@cocotb.test(timeout_time=2000, timeout_unit="us")
async def uart_gpio_registers_and_pins(dut):
    await setup(dut)
    await read_gpio(dut, 0x00, 8)  # WIDTH register in the actual released RTL.
    await read_gpio(dut, 0x04, 0xFF)  # MODE: 1=input, 0=output.
    await read_gpio(dut, 0x08, 0)
    dut.uio_in.value = 0xA6
    await read_gpio(dut, 0x0C, 0xA6)

    await write_gpio(dut, 0x08, 0x1234ABA5)
    assert int(dut.uio_out.value) == 0xA5
    assert int(dut.uio_oe.value) == 0
    await read_gpio(dut, 0x08, 0xA5)  # Truncate writes and zero-extend reads.
    await write_gpio(dut, 0x04, 0xF0)
    assert int(dut.uio_oe.value) == 0x0F
    assert int(dut.uio_out.value) == 0xA5
    # Simulate pin sensing: low output nibble=5, external input nibble=B.
    dut.uio_in.value = 0xB5
    await read_gpio(dut, 0x0C, 0xB5)
    await read_gpio(dut, 0x04, 0xF0)
    await read_gpio(dut, 0x1004, 0xF0)  # The GPIO has only 12 address bits.
    await read_gpio(dut, 0x05, 0)
    await read_gpio(dut, 0x10, 0)
    await write_gpio(dut, 0x00, 0xFFFFFFFF)
    await read_gpio(dut, 0x00, 8)  # WIDTH is read-only.
    await write_gpio(dut, 0x0C, 0)
    await read_gpio(dut, 0x0C, 0xB5)  # INPUT is read-only.
    await write_gpio(dut, 0x04, 0xFF)
    await write_gpio(dut, 0x08, 0)
    await assert_idle(dut)


@cocotb.test(timeout_time=2500, timeout_unit="us")
async def gpio_bit_mapping(dut):
    await setup(dut)
    for bit in range(8):
        mask = 1 << bit
        await write_gpio(dut, 0x04, 0xFF)
        await write_gpio(dut, 0x08, mask)
        assert int(dut.uio_oe.value) == 0
        await write_gpio(dut, 0x04, 0xFF ^ mask)
        assert int(dut.uio_oe.value) == mask
        assert int(dut.uio_out.value) == mask
        await read_gpio(dut, 0x04, 0xFF ^ mask)
        await read_gpio(dut, 0x08, mask)
    await write_gpio(dut, 0x04, 0xFF)
    await write_gpio(dut, 0x08, 0)
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def simultaneous_rx_tx(dut):
    await setup(dut)
    values = [0x00, 0xFF, 0x55, 0xAA]
    tx_monitor = cocotb.start_soon(check_frames(dut.tx_serial, values))
    rx_monitor = cocotb.start_soon(check_rx(dut, values[::-1]))

    async def drive_tx():
        for value in values:
            await queue_tx(dut, value)

    async def drive_serial(line, data):
        for value in data:
            await send_frame(line, value)

    drivers = [
        cocotb.start_soon(drive_tx()),
        cocotb.start_soon(drive_serial(dut.rx_serial, values[::-1])),
    ]
    for task in drivers + [tx_monitor, rx_monitor]:
        await task
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def rx_backpressure(dut):
    await setup(dut)
    dut.rx_ready.value = 0
    await send_frame(dut.rx_serial, 0xA6)
    await FallingEdge(dut.clk)
    assert int(dut.rx_valid.value) == 1
    assert int(dut.rx_data.value) == 0xA6
    # The pending byte must remain stable; a second serial frame cannot be queued.
    sender = cocotb.start_soon(send_frame(dut.rx_serial, 0x39))
    for _ in range(11 * CLOCKS_PER_BIT):
        await RisingEdge(dut.clk)
        await ReadOnly()
        assert int(dut.rx_valid.value) == 1
        assert int(dut.rx_data.value) == 0xA6
    await sender
    await FallingEdge(dut.clk)
    dut.rx_ready.value = 1
    await ClockCycles(dut.clk, 4)
    await assert_idle(dut)
    monitor = cocotb.start_soon(check_rx(dut, [0x5C]))
    await send_frame(dut.rx_serial, 0x5C)
    await monitor


@cocotb.test(skip=PIN_ONLY)
async def tx_valid_held_while_busy(dut):
    await setup(dut)
    monitor = cocotb.start_soon(check_frames(dut.tx_serial, [0x55, 0xCA]))
    await queue_tx(dut, 0x55)
    dut.tx_data.value = 0xCA
    dut.tx_valid.value = 1
    # DATA/VALID are held throughout the busy period, then accepted exactly once.
    for _ in range(12 * CLOCKS_PER_BIT):
        await FallingEdge(dut.clk)
        if int(dut.tx_ready.value):
            break
    else:
        raise AssertionError("TX stayed busy")
    await RisingEdge(dut.clk)
    await FallingEdge(dut.clk)
    dut.tx_valid.value = 0
    await monitor
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def short_start_and_ignored_stop(dut):
    await setup(dut)
    dut.rx_serial.value = 0
    dut.uart_rx.value = 0
    await Timer(4 * CLOCK_PS, unit="ps")  # Less than half a bit.
    dut.rx_serial.value = 1
    dut.uart_rx.value = 1
    await assert_idle(dut)
    # The current RX samples the stop bit but does not validate its level.
    monitor = cocotb.start_soon(check_rx(dut, [0x96]))
    await send_frame(dut.rx_serial, 0x96, stop=0)
    await monitor
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def reset_during_activity(dut):
    await setup(dut)
    await queue_tx(dut, 0x00)
    dut.rx_serial.value = 0
    dut.uart_rx.value = 0
    await Timer(3 * BIT_PS, unit="ps")
    await reset(dut)
    await assert_idle(dut)
    # Reset also discards a received byte held by downstream backpressure.
    dut.rx_ready.value = 0
    await send_frame(dut.rx_serial, 0xE7)
    await FallingEdge(dut.clk)
    assert int(dut.rx_valid.value) == 1
    await reset(dut)
    await assert_idle(dut)
    tx_monitor = cocotb.start_soon(check_frame(dut.tx_serial, 0x81))
    rx_monitor = cocotb.start_soon(check_rx(dut, [0x18]))
    await queue_tx(dut, 0x81)
    await send_frame(dut.rx_serial, 0x18)
    for monitor in [tx_monitor, rx_monitor]:
        await monitor
    await assert_idle(dut)


@cocotb.test()
async def pin_interface_and_reset(dut):
    await setup(dut)
    for level in [0x00, 0x55, 0xAA, 0xFF]:
        dut.unused_ui.value = level & 0x7F
        dut.uio_in.value = level
        dut.ena.value = level & 1  # Advisory: no clock gating or output tri-states.
        await assert_idle(dut, cycles=4)

    dut.uart_rx.value = 0
    await Timer(4 * CLOCK_PS, unit="ps")
    dut.uart_rx.value = 1
    await assert_idle(dut)

    # Reset a partial command, configure output pins, then reset again.
    for value in [0x80, 0x00]:
        await send_frame(dut.uart_rx, value)
    await reset(dut)
    await read_gpio(dut, 0x00, 8)
    await write_gpio(dut, 0x08, 0xFF)
    await write_gpio(dut, 0x04, 0x00)
    assert int(dut.uio_oe.value) == 0xFF
    assert int(dut.uio_out.value) == 0xFF
    reseter = cocotb.start_soon(reset(dut))
    for _ in range(4):
        await RisingEdge(dut.clk)
        if int(dut.rst.value):
            break
    else:
        raise AssertionError("reset was not asserted")
    await Timer(CLOCK_PS // 3, unit="ps")
    assert int(dut.uio_oe.value) == 0, "reset must release GPIO outputs"
    assert int(dut.uio_out.value) == 0
    await reseter
    await read_gpio(dut, 0x04, 0xFF)
    await read_gpio(dut, 0x08, 0)
    await assert_idle(dut)


async def axi_write_slave(dut, memory, completed):
    address = data = None
    cycle = 0
    while address is None or data is None:
        await FallingEdge(dut.clk)
        cycle += 1
        dut.axi_awready.value = int(address is None and cycle % 3 == 0)
        dut.axi_wready.value = int(data is None and cycle % 4 == 0)
        await RisingEdge(dut.clk)
        if int(dut.axi_awvalid.value) and int(dut.axi_awready.value):
            address = int(dut.axi_awaddr.value)
            assert int(dut.axi_awprot.value) == 0
        if int(dut.axi_wvalid.value) and int(dut.axi_wready.value):
            data = int(dut.axi_wdata.value)
            assert int(dut.axi_wstrb.value) == 0xF
    await FallingEdge(dut.clk)
    dut.axi_awready.value = 0
    dut.axi_wready.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    dut.axi_bvalid.value = 1
    while True:
        await RisingEdge(dut.clk)
        if int(dut.axi_bready.value):
            break
    memory[address] = data
    completed.append((address, data))
    await FallingEdge(dut.clk)
    dut.axi_bvalid.value = 0


async def axi_read_slave(dut, memory, addresses):
    for index, expected in enumerate(addresses):
        cycle = 0
        while True:
            await FallingEdge(dut.clk)
            cycle += 1
            dut.axi_arready.value = int(cycle % 3 == 0)
            await RisingEdge(dut.clk)
            if int(dut.axi_arvalid.value) and int(dut.axi_arready.value):
                address = int(dut.axi_araddr.value)
                assert address == expected
                assert int(dut.axi_arprot.value) == 0
                break
        await FallingEdge(dut.clk)
        dut.axi_arready.value = 0
        await ClockCycles(dut.clk, 3 + index % 4)
        await FallingEdge(dut.clk)
        dut.axi_rdata.value = memory[address]
        # The released byte protocol forwards data and does not encode RRESP.
        dut.axi_rresp.value = 2 if index == len(addresses) - 1 else 0
        dut.axi_rvalid.value = 1
        while True:
            await RisingEdge(dut.clk)
            if int(dut.axi_rready.value):
                break
        await FallingEdge(dut.clk)
        dut.axi_rvalid.value = 0


@cocotb.test(skip=PIN_ONLY, timeout_time=5000, timeout_unit="us")
async def uart_bridge_commands_and_read_serialization(dut):
    await setup(dut)
    base = 0x120
    addresses = [base + index * 4 for index in range(64)]
    memory = {
        address: int.from_bytes(bytes(range(index * 4, index * 4 + 4)), "big")
        for index, address in enumerate(addresses)
    }
    memory[base] = 0xDEADBEEF
    completed = []
    writer = cocotb.start_soon(axi_write_slave(dut, memory, completed))
    no_ack = cocotb.start_soon(assert_idle(dut, cycles=8 * 10 * CLOCKS_PER_BIT + 64))
    command = (0x80000000 | base).to_bytes(4, "big") + (0x00010203).to_bytes(4, "big")
    for value in command:
        await send_frame(dut.bridge_rx, value)
    await with_timeout(writer, 100, "us")
    await no_ack
    assert completed == [(base, 0x00010203)]

    reader = cocotb.start_soon(axi_read_slave(dut, memory, addresses))
    returned = cocotb.start_soon(check_frames(dut.bridge_tx, range(256), timeout_us=50))
    for address in addresses:
        for value in address.to_bytes(4, "big"):
            await send_frame(dut.bridge_rx, value)
    await returned
    await reader
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY, timeout_time=200, timeout_unit="us")
async def bridge_reset_flushes_partial_command(dut):
    await setup(dut)
    for value in [0x80, 0x12, 0x34]:
        await send_frame(dut.bridge_rx, value)
    await reset(dut)
    assert int(dut.axi_awvalid.value) == 0
    assert int(dut.axi_wvalid.value) == 0
    assert int(dut.axi_arvalid.value) == 0
    memory = {0x240: 0x13579BDF}
    reader = cocotb.start_soon(axi_read_slave(dut, memory, [0x240]))
    returned = cocotb.start_soon(check_frames(dut.bridge_tx, bytes.fromhex("13579bdf"), timeout_us=50))
    for value in (0x240).to_bytes(4, "big"):
        await send_frame(dut.bridge_rx, value)
    await returned
    await reader
    await assert_idle(dut)
