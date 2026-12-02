# fpga-utilities bridge

Imported from the `AXI4S_to_AXI4L.zip` and `AXI4L_GPIO.zip` assets of
[simgug/fpga-utilities v0.3.0](https://github.com/simgug/fpga-utilities/releases/tag/v0.3.0).
`provenance.json` records the release URL and verified archive/source SHA-256 values.
The included CERN-OHL-P-2.0 license applies to these upstream units.

The eight released HDL units are embedded verbatim apart from line endings in
`src/uart.vhdl`, in manifest dependency order. A single compilation unit is
required by Tiny Tapeout's per-file VHDL conversion. Original author/version
notices are retained. The local `UART_AXI4L` integration and Tiny Tapeout top
follow the released units; they are not part of the upstream release.

Both FIFO depths are overridden to 2 bytes in the local integration, instead
of the release's 8-byte input and 1024-byte output defaults. The released HDL
is otherwise unmodified. Keep this provenance and license when updating it.

The released GPIO VHDL has 12-bit addresses and WIDTH/MODE/OUTPUT/INPUT at
0/4/8/12, with MODE bit 1 selecting input. Its bundled cocotb tests agree.
The release's GPIO README describes a different interface; this integration
uses the actual VHDL and tests as the source of truth. The local Tiny Tapeout
wrapper inverts GPIO_E for active-high output enables and adds two input
sampling stages before GPIO_I. These changes do not modify the released unit.
