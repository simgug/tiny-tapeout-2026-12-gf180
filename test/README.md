# UART testbench

The native VHDL harness (`tb.vhd`) instantiates the Tiny Tapeout top, separate
RX/TX cores, and the reusable `UART_AXI4L` chain with an AXI4-Lite target driven
only by cocotb. All instances use a 32 MHz clock and 2 Mbaud, with 16 clocks per UART
bit. `test.py` drives the public serial and streaming ports; it does not depend
on internal state names.

Both harnesses map UART RX to `ui_in[1]` and UART TX to `uo_out[0]`.
The other dedicated input pins are driven through `unused_ui`.

## Run locally

Install GHDL 2.0 or newer, GNU Make, and Python in the same environment, then:

```sh
python -m pip install -r test/requirements.txt
cd test
make -B SIM=ghdl
python -m cocotb_tools.check_results results.xml
```

Run those commands from the repository root, entering `test` once. The existing
cocotb 2.1.0 dependency is retained. GHDL is the default simulator; Icarus cannot
compile the VHDL sources. No PDK is needed for RTL simulation.

On Windows, use a shell with the Unix utilities required by cocotb's Makefiles,
and put GHDL on `PATH`. If GHDL cannot load `cocotbvpi_ghdl.dll`, also add the
GHDL `lib` directory and the Python environment's `cocotb/libs` directory to
`PATH`. See [cocotb's GHDL notes](https://docs.cocotb.org/en/stable/simulator_support.html#ghdl).

The design source is `src/uart.vhdl`: the complete dependency hierarchy is kept together so
the Tiny Tapeout GDS action can convert the complete hierarchy in one GHDL
invocation. Do not split it into separately converted files or rename it to
`.vhd`; neither works with the current conversion path.

## Coverage

- Reset and idle levels, Tiny Tapeout pin mapping, unused outputs, and reset
  recovery during partial commands and release of driven GPIO pins.
- All 256 TX bytes, checking start/data/stop levels every system-clock interval.
- All 256 RX bytes as consecutive frames, with serial edges offset from `CLK`.
- Real UART access to the connected GPIO: WIDTH/MODE/OUTPUT/INPUT registers,
  zero extension/write truncation, read-only and unmapped accesses, 4 KiB
  aliases, mixed directions, and stable sampled inputs.
- All eight GPIO data/enable bit mappings, including active-high Tiny Tapeout
  output enables and reset release of driven pins.
- Concurrent standalone RX/TX.
- Complete UART RX -> released bridge -> UART TX transactions against a
  simulation-only AXI4-Lite target, including an independently stalled write,
  64 reads returning all 256 byte values, full strobes, and delayed responses.
- No write acknowledgment; reset discards a partial command before the next read.
- Stable RX data under backpressure, loss of a subsequent frame while blocked,
  and reception after releasing backpressure.
- TX data/valid held while busy, accepted once when ready.
- Rejection of a short start pulse and acceptance of a low stop bit, matching
  the current receiver's absence of framing-error detection.
- Reset during RX/TX activity and with a pending received byte, followed by recovery.

Serial and handshake waits are bounded so missing output fails the test.
`results.xml` records the results. `tb.vcd` records the simulation signals:

```sh
gtkwave tb.vcd tb.gtkw
# or
surfer tb.vcd
```

## Gate-level simulation

After hardening, use the submitted netlist and an installed GF180 PDK:

```sh
cd test
cp ../tt_submission/tt_um_simgug.v gate_level_netlist.v
make -B GATES=yes
python -m cocotb_tools.check_results results.xml
```

Run from the repository root and set `PDK_ROOT` to the directory containing
`gf180mcuD`. `GATES=yes` selects the template's Icarus/GF180 flow and `tb.v`;
it does not require GHDL. Four pin-level tests exercise reset/idle, UART GPIO
register/pin access, all eight GPIO bit mappings, and pin/reset behavior.
Nine standalone-core and simulation-target tests are skipped because those
extra instances are absent from the hardened design. The native suite runs
all 13 tests. The gate-level waveform is `tb.fst`.

The standalone test action installs GHDL, runs the native VHDL suite with
`SIM=ghdl`, and uploads `results.xml` and `tb.vcd`. The GDS action provisions
GHDL for conversion and its gate-level action supplies the netlist/PDK. A local
converted-Verilog test is not a substitute for a hardened-netlist test.

See the [Tiny Tapeout test guide](https://tinytapeout.com/hdl/testing/) and
[project documentation](../docs/info.md) for integration details.
