## How it works

This GlobalFoundries 180 nm Tiny Tapeout project (`gf180mcuD`) connects:

```text
UART_RX -> AXI4S_TO_AXI4L -> UART_TX
                  |
             AXI4L_GPIO -> uio[7:0]
```

UART RX converts serial bytes into an 8-bit ready/valid stream. The released
bridge assembles command words and issues 32-bit AXI4-Lite transactions. Read
results are serialized back into bytes and sent through UART TX. This replaces
the previous byte echo behavior.

### GPIO target

The Tiny Tapeout top connects `UART_AXI4L` to the released `AXI4L_GPIO` block,
configured for eight bidirectional pins on `uio[7:0]`. UART read commands now
return real GPIO register data. There is no simulation-only target in the
chip hierarchy.

The footprint is fixed at **1x1 tile**. Both FIFOs use the minimum supported
depth of two bytes to leave room for the GPIO and physical repair cells.
Placement targets 80% density; timing and physical checks remain enabled.

The GPIO's `GPIO_E` polarity is 1=input, while Tiny Tapeout's `uio_oe` polarity
is 1=output, so the wrapper explicitly inverts it. All pins are inputs after
reset. `uio_out` carries the output register; a pin drives that value only when
its corresponding `uio_oe` bit is one. Two sampling registers precede the
GPIO block's own input register. Allow at least three clocks for a stable
external level to be captured. These stages are not a debouncer or proof of
physical CDC signoff.

The released GPIO RTL has 12-bit address ports. The wrapper connects the low
12 master address bits, so the 4 KiB register window aliases every 4 KiB; no
upper-address decoder is present. The GPIO has no `WSTRB` or protection inputs:
the bridge always performs full-word writes, and these unused master outputs
are left open.

| Byte offset | Register | Access | Reset / meaning |
| --- | --- | --- | --- |
| `0x00` | WIDTH | Read-only | 8 |
| `0x04` | MODE | Read/write | `0xFF`; 1=input, 0=output for each bit |
| `0x08` | OUTPUT | Read/write | 0; low eight data bits retained |
| `0x0C` | INPUT | Read-only | Sampled pin levels, zero-extended to 32 bits |

Unmapped or misaligned offsets read as zero; writes to them and to read-only
registers have no effect. Responses are `OKAY`. This map and polarity follow
the actual released VHDL and bundled tests; the release's GPIO README describes
a different interface and must not be used as the register-map reference.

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
| Bridge input / output FIFO | 2 bytes / 2 bytes |

`SYS_CLK_HZ`, `UART_CLK_HZ`, and FIFO depths are elaboration-time generics.
The clock must be an integer multiple of the baud rate; the UART cores
recommend at least 16 clocks per bit. FIFO depths must be powers of two greater
than one. The local integration overrides the bridge's 8-byte input and 1024-byte
output FIFO defaults to two bytes each. The standalone UART cores default to 100 MHz; the
integration overrides them to 32 MHz.

`rst_n` is synchronous and active low. Hold it low across a rising `clk` edge
to discard partial UART frames, partial commands, pending AXI transactions,
and buffered stream data. It also clears GPIO output data and restores input
mode on all pins. Internally it becomes active-high `RST` for the bridge/UART. TX counters
are explicitly reset for deterministic ASIC startup. Reset must be applied
before use; declaration initializers are not a hardware reset.

The receiver uses two synchronization registers and samples near bit centers.
It rejects short start pulses and samples but does not validate the stop bit.
There is no parity, framing-error, break, or overflow indication.

### Command protocol

All 32-bit protocol fields are sent most-significant **byte** first, even
though UART sends bits within each byte least-significant bit first.

| Operation | Input bytes | Output bytes |
| --- | --- | --- |
| Write | Four-byte command/address with bit 31 set, then four-byte data | None; no write acknowledgment |
| Read | Four-byte command/address with bit 31 clear | Four-byte read data, most-significant byte first |

Bit 31 is removed from the AXI address; bits 30:0 form the byte address.
Writes use all four byte strobes. For example, `80 00 00 08 00 00 00 A5`
sets OUTPUT to `0xA5`. A subsequent `00 00 00 08` reads OUTPUT and returns
`00 00 00 A5`.

The released protocol does not report `BRESP` or `RRESP` to the serial host.
A later read can overtake a stalled write: the independent read/write masters
do not provide a write-completion fence. Sending the last write byte is not
proof that the AXI write has completed.

### Pins, source layout, and release provenance

| Signal | Function |
| --- | --- |
| `clk` | 32 MHz system clock |
| `rst_n` | Active-low synchronous reset |
| `ui_in[1]` | UART RX; keep high when idle |
| `uo_out[0]` | UART TX; GPIO read responses, idle high between frames |
| `uo_out[7:1]` | Driven low |
| `uio[7:0]` | GPIO0 through GPIO7; individually programmable direction |
| `ui_in[7:2]`, `ui_in[0]` | Unused |
| `ena` | Advisory; the design runs continuously while clocked |

The RX/TX assignment follows Tiny Tapeout's recommended
[UART-to-USB pinout](https://tinytapeout.com/specs/pinouts/#uart-to-usb).

The bridge, its dependencies, and GPIO come from `AXI4S_to_AXI4L.zip` and
`AXI4L_GPIO.zip` in
[simgug/fpga-utilities v0.3.0](https://github.com/simgug/fpga-utilities/releases/tag/v0.3.0).
All eight released HDL units are unmodified apart from line endings. Their
license and verified archive/source hashes are in `third_party/fpga-utilities`.

`info.yaml` lists `src/uart.vhdl`, containing the UART cores, released bridge
hierarchy, GPIO, reusable `UART_AXI4L` integration, and final Tiny Tapeout top in
dependency order. A single `.vhdl` file is needed by the current template's
per-file GHDL conversion; `.vhd` does not trigger conversion. Generated Verilog
under `src/generated/` is ignored build output.

The standalone test action runs GHDL. The GDS action converts VHDL and hardens
the Tiny Tapeout top; gate-level tests use Icarus and the GF180 cell models.
Passing RTL or pin-level tests does not establish physical timing, tile fit,
or physical CDC qualification. See the official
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

The 13 native tests cover UART framing/backpressure, the connected GPIO chip
through its real UART pins, and the reusable bridge with a simulation-only
AXI4-Lite target for controlled stalls. GPIO checks include register readback,
write truncation, read-only/unmapped addresses, the 4 KiB alias, mixed directions,
all eight output-enable/data mappings, input sampling, and reset release of
driven pins. The separate model target checks an independently stalled write
and 64 reads returning all 256 byte values. Results and waveforms are
`results.xml` and `tb.vcd`; see `test/README.md`.

### Hardware commands

Select the project, provide 32 MHz, keep RX high, and apply reset. Use a
2 Mbaud 8N1 serial host with no flow control. Send one read command and receive
its four response bytes before issuing the next read, to avoid filling the
finite FIFOs. Writes produce no UART acknowledgment.

| Action | Send (hex bytes) | Receive |
| --- | --- | --- |
| Read WIDTH | `00 00 00 00` | `00 00 00 08` |
| Preload output to `0xA5` | `80 00 00 08 00 00 00 A5` | Nothing |
| Select all pins as outputs | `80 00 00 04 00 00 00 00` | Nothing |
| Read OUTPUT | `00 00 00 08` | `00 00 00 A5` |
| Release all pins to input mode | `80 00 00 04 00 00 00 FF` | Nothing |
| Read sampled inputs | `00 00 00 0C` | `00 00 00 xx` |

Preload OUTPUT while pins are inputs, then select the desired output directions.
To drive only GPIO0, write MODE=`0xFE`; to restore it as an input, write
MODE=`0xFF`. Avoid having external hardware drive a pin configured as an output.

## External hardware

RTL simulation needs no external hardware. A fabricated, completed project
needs a suitable Tiny Tapeout board, 32 MHz clock, and a logic-level UART
host capable of 2 Mbaud. Connect host TX to project RX, project TX to host RX,
and share ground. Match logic levels to the specific board; use level shifting
if needed. Do not connect RS-232 voltages directly. An oscilloscope or logic
analyzer can check 500 ns bit periods and UART read responses. Connect test inputs or loads to `uio[7:0]` as needed,
respecting the selected directions and the board's electrical limits.
