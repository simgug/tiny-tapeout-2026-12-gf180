# SPDX-FileCopyrightText: © 2024 Tiny Tapeout
# SPDX-License-Identifier: Apache-2.0

"""Exercise the VHDL echo top and its independent UART cores."""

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


async def check_frame(line, value):
    await with_timeout(FallingEdge(line), 12, "us")
    # Check every system-clock interval, including start and stop bit widths.
    await Timer(CLOCK_PS // 4, unit="ps")
    for bit, expected in enumerate([0, *((value >> bit) & 1 for bit in range(8)), 1]):
        for tick in range(CLOCKS_PER_BIT):
            assert int(line.value) == expected, (
                f"byte 0x{value:02x}, frame bit {bit}, tick {tick}: "
                f"expected {expected}, got {line.value}"
            )
            await Timer(CLOCK_PS, unit="ps")


async def check_frames(line, values):
    for value in values:
        await check_frame(line, value)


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


@cocotb.test()
async def echo_all_bytes(dut):
    await setup(dut)
    monitor = cocotb.start_soon(check_frames(dut.uart_tx, range(256)))
    await Timer(5_000, unit="ps")
    for value in range(256):
        await send_frame(dut.uart_rx, value)
        # No FIFO or external flow control: allow one idle bit between frames.
        await Timer(BIT_PS, unit="ps")
    await monitor
    await assert_idle(dut)


@cocotb.test(skip=PIN_ONLY)
async def simultaneous_rx_tx_and_echo_burst(dut):
    await setup(dut)
    values = [0x00, 0xFF, 0x55, 0xAA]
    tx_monitor = cocotb.start_soon(check_frames(dut.tx_serial, values))
    rx_monitor = cocotb.start_soon(check_rx(dut, values[::-1]))
    echo_monitor = cocotb.start_soon(check_frames(dut.uart_tx, values))

    async def drive_tx():
        for value in values:
            await queue_tx(dut, value)

    async def drive_serial(line, data):
        for value in data:
            await send_frame(line, value)

    drivers = [
        cocotb.start_soon(drive_tx()),
        cocotb.start_soon(drive_serial(dut.rx_serial, values[::-1])),
        cocotb.start_soon(drive_serial(dut.uart_rx, values)),
    ]
    for task in drivers + [tx_monitor, rx_monitor, echo_monitor]:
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
    echo_monitor = cocotb.start_soon(check_frame(dut.uart_tx, 0x42))
    await queue_tx(dut, 0x81)
    await send_frame(dut.rx_serial, 0x18)
    await send_frame(dut.uart_rx, 0x42)
    for monitor in [tx_monitor, rx_monitor, echo_monitor]:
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

    # Reset a partial received frame before it can produce an echo.
    dut.uart_rx.value = 0
    await Timer(3 * BIT_PS, unit="ps")
    await reset(dut)
    await assert_idle(dut)

    # Reset while the echoed zero byte is being transmitted.
    await send_frame(dut.uart_rx, 0x00)
    await Timer(BIT_PS, unit="ps")
    assert int(dut.uart_tx.value) == 0
    await reset(dut)
    await assert_idle(dut)

    monitor = cocotb.start_soon(check_frame(dut.uart_tx, 0xA5))
    await send_frame(dut.uart_rx, 0xA5)
    await monitor
    await assert_idle(dut)
