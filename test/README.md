# UART testbench

The native VHDL harness (`tb.vhd`) instantiates the echo top and separate RX/TX
cores. All instances use a 32 MHz clock and 2 Mbaud, with 16 clocks per UART
bit. `test.py` drives the public serial and streaming ports; it does not depend
on internal state names.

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

## Coverage

- Reset and idle levels.
- All 256 TX bytes, checking start/data/stop levels every system-clock interval.
- All 256 RX bytes as consecutive frames, with serial edges offset from `CLK`.
- All 256 bytes echoed through the project top, with an extra idle bit between frames.
- Concurrent RX/TX and a four-byte back-to-back echo burst.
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

## Template flow blockers

The GitHub Actions and RTL are unchanged by this documentation/testbench work.
The template test action installs only Icarus; it does not provision the GHDL
required by this Makefile. Therefore this local test setup alone does not make
that action pass.

The top also lacks the required Tiny Tapeout pin interface. `make GATES=yes`
stops with an explicit integration error until a compliant wrapper and matching
hardened netlist exist. The original Verilog `tb.v` is retained as template
scaffolding and is not used by the native VHDL tests. No gate-level pass is claimed.
See the [Tiny Tapeout test guide](https://tinytapeout.com/hdl/testing/) and
[project documentation](../docs/info.md) for integration details.
