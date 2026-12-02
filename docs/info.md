## How it works

This GlobalFoundries 180 nm Tiny Tapeout project (`gf180mcuD`) connects:

```text
UART_RX -> AXI4S_TO_AXI4L -> UART_TX
                  |
             AXI4-Lite master (not connected yet)
```

UART RX converts serial bytes into an 8-bit ready/valid stream. The released
bridge assembles command words and issues 32-bit AXI4-Lite transactions. Read
results are serialized back into bytes and sent through UART TX. This replaces
the previous byte echo behavior.

### Current integration status

The Tiny Tapeout top instantiates the reusable `UART_AXI4L` chain and leaves
all AXI4-Lite master outputs `open`. `AWREADY`, `WREADY`, `ARREADY`, `BVALID`,
and `RVALID` are tied low; `BRESP`, `RRESP`, and `RDATA` are tied to zero.
No register bank, dummy slave, or synthetic read response is present in hardware.

Consequently, writes and reads cannot complete on the chip and UART TX remains
idle high. A read waits indefinitely for its target; subsequent commands can
fill the input buffering. Reset is required to discard stalled work. The
UART has no external flow-control signal, so additional traffic can be lost
once buffering and the pending RX byte are occupied.

Synthesis may remove unused or unreachable bridge logic while the AXI4-Lite
side is disconnected. This is an integration stub, not a functional UART
register-access peripheral or a fabrication-ready bridge. The native tests
also instantiate `UART_AXI4L` with a simulation-only AXI4-Lite slave to verify
the complete command/response path. That slave is not in the chip top.

### UART and buffering

| Parameter | Value |
| --- | --- |
| System clock | 32 MHz (31.25 ns period) |
| Baud rate | 2,000,000 baud |
| System clocks per bit | 16 |
| Bit duration | 500 ns |
| Frame | 8N1: one start bit, eight data bits, no parity, one stop bit |
| Bit order within a byte | Least significant bit first |
| Idle level | High |
| Frame duration | 5 us |
| Bridge input / output FIFO | 8 bytes / 8 bytes |

`SYS_CLK_HZ`, `UART_CLK_HZ`, and FIFO depths are elaboration-time generics.
The clock must be an integer multiple of the baud rate; the UART cores
recommend at least 16 clocks per bit. FIFO depths must be powers of two greater
than one. The local integration overrides the bridge's 1024-byte output FIFO
default to eight bytes. The standalone UART cores default to 100 MHz; the
integration overrides them to 32 MHz.

`rst_n` is synchronous and active low. Hold it low across a rising `clk` edge
to discard partial UART frames, partial commands, pending AXI transactions,
and buffered stream data. Internally it becomes active-high `RST`. TX counters
are explicitly reset for deterministic ASIC startup. Reset must be applied
before use; declaration initializers are not a hardware reset.

The receiver uses two synchronization registers and samples near bit centers.
It rejects short start pulses and samples but does not validate the stop bit.
There is no parity, framing-error, break, or overflow indication.

### Command protocol when an AXI4-Lite target is attached

All 32-bit protocol fields are sent most-significant **byte** first, even
though UART sends bits within each byte least-significant bit first.

| Operation | Input bytes | Output bytes |
| --- | --- | --- |
| Write | Four-byte command/address with bit 31 set, then four-byte data | None; no write acknowledgment |
| Read | Four-byte command/address with bit 31 clear | Four-byte read data, most-significant byte first |

Bit 31 is removed from the AXI address; bits 30:0 form the byte address.
Writes use all four byte strobes. For example, `80 00 01 20 89 AB CD EF`
requests writing `0x89ABCDEF` to byte address `0x120`. `00 00 01 20`
requests reading that address. With a responding target, the example read
would return `89 AB CD EF`; with the current unconnected target, it returns
nothing.

The released protocol does not report `BRESP` or `RRESP` to the serial host.
A later read can overtake a stalled write: the independent read/write masters
do not provide a write-completion fence. Sending the last write byte is not
proof that the AXI write has completed.

### Pins, source layout, and release provenance

| Signal | Function |
| --- | --- |
| `clk` | 32 MHz system clock |
| `rst_n` | Active-low synchronous reset |
| `ui_in[0]` | UART RX; keep high when idle |
| `uo_out[0]` | UART TX; idle high with the AXI4-Lite target disconnected |
| `uo_out[7:1]` | Driven low |
| `uio_out`, `uio_oe` | Driven low; bidirectional pins remain inputs |
| `ui_in[7:1]`, `uio_in` | Unused |
| `ena` | Advisory; the design runs continuously while clocked |

The bridge and its FIFO, upsizer, downsizer, decoder, and AXI read/write
masters come from the `AXI4S_to_AXI4L.zip` asset of
[simgug/fpga-utilities v0.3.0](https://github.com/simgug/fpga-utilities/releases/tag/v0.3.0).
The seven released HDL units are unmodified apart from line endings. Their
license and verified archive/source hashes are in `third_party/fpga-utilities`.

`info.yaml` lists `src/uart.vhdl`, containing the UART cores, released bridge
hierarchy, reusable `UART_AXI4L` integration, and final Tiny Tapeout top in
dependency order. A single `.vhdl` file is needed by the current template's
per-file GHDL conversion; `.vhd` does not trigger conversion. Generated Verilog
under `src/generated/` is ignored build output.

The standalone test action runs GHDL. The GDS action converts VHDL and hardens
the Tiny Tapeout top; gate-level tests use Icarus and the GF180 cell models.
Passing RTL or pin-level tests does not establish physical timing, tile fit,
or preservation of disconnected logic. See the official
[top-level interface requirements](https://tinytapeout.com/hdl/important/),
[VHDL guidance](https://tinytapeout.com/faq/#can-i-use-a-different-hdl-instead-of-verilog),
and [testing guide](https://tinytapeout.com/hdl/testing/).

## How to test

Install GHDL, GNU Make, Python, and the dependencies, then run:

```sh
python -m pip install -r test/requirements.txt
cd test
make -B SIM=ghdl
python -m cocotb_tools.check_results results.xml
```

The 12 native tests cover standalone UART framing and backpressure, chip pin
behavior with the AXI4-Lite bus disconnected, and the complete UART/bridge/UART
path with a simulation-only target. The target stalls the AXI address/data
channels independently and delays responses. A write followed by 64 reads
checks exact addresses, data, full strobes, and all 256 returned byte values.
Additional tests verify no write acknowledgment and reset of a partial command.
Results and waveforms are `results.xml` and `tb.vcd`; see `test/README.md`.

For hardware, select the project, provide 32 MHz, keep RX high, and apply reset.
Use a 2 Mbaud 8N1 serial host with no flow control. The current top must remain
silent after commands because no AXI4-Lite target is attached. Functional
register reads and writes require connecting a target in the RTL first.

## External hardware

RTL simulation needs no external hardware. A fabricated, completed project
would need a suitable Tiny Tapeout board, 32 MHz clock, and a logic-level UART
host capable of 2 Mbaud. Connect host TX to project RX, project TX to host RX,
and share ground. Match logic levels to the specific board; use level shifting
if needed. Do not connect RS-232 voltages directly. An oscilloscope or logic
analyzer can check 500 ns bit periods and the currently idle TX signal.
