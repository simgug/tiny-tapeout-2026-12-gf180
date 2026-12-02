## How it works

This project implements a minimal UART echo device for the GlobalFoundries
180 nm Tiny Tapeout shuttle (`gf180mcuD`). The receiver converts each serial
byte into an 8-bit ready/valid transfer, connected directly to the transmitter.
The transmitter sends the same byte back on `UART_TX`.

The default configuration is:

| Parameter | Value |
| --- | --- |
| System clock | 32 MHz (31.25 ns period) |
| Baud rate | 2,000,000 baud |
| System clocks per bit | 16 |
| Bit duration | 500 ns |
| Frame | 8N1: one start bit, eight data bits, no parity, one stop bit |
| Bit order | Least significant bit first |
| Idle level | High |
| Frame duration | 5 us |

`SYS_CLK_HZ` and `UART_CLK_HZ` are elaboration-time generics, not runtime
registers. The system clock must be an integer multiple of the baud rate;
the cores recommend at least 16 system clocks per bit. The standalone RX/TX
entities default to 100 MHz, while the echo top overrides them to 32 MHz.

`rst_n` is synchronous and active low at the Tiny Tapeout interface. Hold it
low across a rising `clk` edge to clear reception, discard a pending byte, and
abort transmission. Internally it is inverted into the cores' active-high `RST`.
The TX tick and bit counters are explicitly reset for deterministic ASIC startup. TX returns
high after reset. Reset must be applied before use; declaration initializers
are not a substitute for a hardware reset.

The receiver synchronizes the input through two registers, accepts a start
pulse after approximately half a bit, and samples data near the center of
each bit. It samples the stop bit but does not check its level. There is no
parity, framing-error, break, or overflow indication.

The internal streaming interface transfers a byte when `TVALID` and `TREADY`
are both high at a rising clock edge. A pending received byte stays valid and
stable until accepted. While it is pending, the receiver cannot receive another
frame. There are no FIFOs or external flow-control signals. For reliable echo
operation, leave at least one additional idle bit between input frames; short
back-to-back bursts are tested, but unlimited continuous traffic is not a
supported throughput guarantee.

### Tiny Tapeout interface and VHDL conversion

| Signal | Function |
| --- | --- |
| `clk` | 32 MHz system clock |
| `rst_n` | Active-low synchronous reset |
| `ui_in[0]` | UART RX; keep high when idle |
| `uo_out[0]` | UART TX |
| `uo_out[7:1]` | Driven low |
| `uio_out`, `uio_oe` | Driven low; all bidirectional pins remain inputs |
| `ui_in[7:1]`, `uio_in` | Unused |
| `ena` | Advisory; the UART runs continuously while clocked |

`info.yaml` lists `src/uart.vhdl`, which contains the RX core, TX core, and
Tiny Tapeout top in dependency order. This single file is the source of truth.
The `.vhdl` extension is required by the current Tiny Tapeout converter;
`.vhd` does not trigger conversion. Keeping the hierarchy together also lets
GHDL resolve direct entity instantiations and apply the 32 MHz / 2 Mbaud
generic values during its per-file conversion. The flow generates Verilog
under `src/generated/`; those files are build artifacts and are ignored by Git.

The existing GitHub Actions are unchanged. The GDS action already installs
GHDL and converts this VHDL source. The separate template test action installs
Icarus only; native VHDL tests still need GHDL provisioned in that environment.
Gate-level tests use Icarus, the hardened netlist, and GF180 standard-cell
models. RTL or converted-Verilog simulation does not establish physical timing,
tile fit, or fabrication readiness.

See the official [top-level interface requirements](https://tinytapeout.com/hdl/important/),
[VHDL guidance](https://tinytapeout.com/faq/#can-i-use-a-different-hdl-instead-of-verilog),
and [testbench guide](https://tinytapeout.com/hdl/testing/).

## How to test

### RTL simulation

Install GHDL, GNU Make, Python, and the dependencies in `test/requirements.txt`.
From the repository root:

```sh
python -m pip install -r test/requirements.txt
cd test
make -B SIM=ghdl
python -m cocotb_tools.check_results results.xml
```

The native VHDL harness instantiates the actual echo top and independent RX/TX
cores at 32 MHz and 2 Mbaud. The cocotb suite checks all 256 byte values in TX,
RX, and echo operation; frame levels and bit durations; consecutive RX frames;
simultaneous RX/TX; a short back-to-back echo burst; ready/valid backpressure;
short start-pulse rejection; ignored stop-bit validation; and reset recovery.
The suite also checks the Tiny Tapeout pin mapping, unused outputs, and
active-low reset during reception and transmission. It produces `results.xml`
and `tb.vcd`. See `test/README.md` for setup and
waveform viewing.

### Hardware procedure

Select the project, provide a 32 MHz clock, hold the external RX line high,
and apply the active-low `rst_n` reset. Configure the serial host for 2 Mbaud, eight data bits, no parity,
one stop bit, and no flow control. Send known bytes such as `00`, `FF`, `55`,
and `AA`, leaving at least 500 ns of extra idle time between frames, or send
one byte and wait for its echo before sending the next. Check that the returned
bytes match. Serial framing uses idle high and a low start bit.

## External hardware

RTL simulation needs no external hardware. Testing a fabricated, integrated
project requires a suitable Tiny Tapeout board, a 32 MHz clock source, and a
logic-level UART host capable of 2 Mbaud (for example, a microcontroller or
USB-UART adapter). Connect host TX to project RX, project TX to host RX, and
share ground. Match logic levels to the specific board's I/O requirements;
use a level shifter if needed. An oscilloscope or logic analyzer can verify
500 ns bit periods. Do not connect RS-232 voltage levels directly.
