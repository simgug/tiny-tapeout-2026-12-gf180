# Makefile
# See https://docs.cocotb.org/en/stable/quickstart.html for more info

# defaults
SIM ?= ghdl
FST ?= -fst # Use more efficient FST format
SRC_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../src)
PROJECT_SOURCES = UART_RX.vhd UART_TX.vhd tt_um_simgug.vhd

ifneq ($(GATES),yes)

# RTL simulation:
SIM_BUILD				= sim_build/rtl
TOPLEVEL_LANG = vhdl
VHDL_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
VHDL_SOURCES += $(CURDIR)/tb.vhd
GHDL_ARGS += --std=08
SIM_ARGS += --vcd=tb.vcd

ifneq ($(SIM),ghdl)
$(error Current RTL is VHDL; run make SIM=ghdl with GHDL installed)
endif

else

# Gate level simulation:
$(error Gate-level tests require a Tiny Tapeout pin wrapper and a matching hardened netlist; current RTL has only CLK/RST/UART_RX/UART_TX ports)
SIM_BUILD				= sim_build/gl
COMPILE_ARGS    += -DGL_TEST
COMPILE_ARGS    += -DFUNCTIONAL
COMPILE_ARGS    += -DUSE_POWER_PINS
COMPILE_ARGS    += -DSIM
COMPILE_ARGS    += -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog/gf180mcu_fd_sc_mcu7t5v0.v

# this gets copied in by the GDS action workflow
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

TOPLEVEL = tb

# List test modules to run, separated by commas and without the .py suffix:
COCOTB_TEST_MODULES = test

# include cocotb's make rules to take care of the simulator setup
include $(shell cocotb-config --makefiles)/Makefile.sim
