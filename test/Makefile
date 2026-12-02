# Native VHDL RTL tests, or the template's GF180 gate-level simulation.
ifeq ($(MAKECMDGOALS),clean)
# The GL action cleans before setting GATES=yes, and does not install GHDL.
PYTHON ?= python
.PHONY: clean
clean:
	$(PYTHON) -c "from pathlib import Path; import shutil; shutil.rmtree('sim_build', ignore_errors=True); [Path(p).unlink(missing_ok=True) for p in ('results.xml', 'tb.vcd', 'tb.fst')]"
else

SRC_DIR := $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../src)
PROJECT_SOURCES = uart.vhdl
export GATES

ifeq ($(GATES),yes)
SIM ?= icarus
TOPLEVEL_LANG = verilog
SIM_BUILD = sim_build/gl
FST ?= -fst
COMPILE_ARGS += -DGL_TEST -DFUNCTIONAL -DUSE_POWER_PINS -DSIM -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/gf180mcuD/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog/gf180mcu_fd_sc_mcu7t5v0.v
VERILOG_SOURCES += $(CURDIR)/gate_level_netlist.v $(CURDIR)/tb.v
else
SIM ?= ghdl
TOPLEVEL_LANG = vhdl
SIM_BUILD = sim_build/rtl
VHDL_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES)) $(CURDIR)/tb.vhd
GHDL_ARGS += --std=08
SIM_ARGS += --vcd=tb.vcd
ifneq ($(SIM),ghdl)
$(error Current RTL is VHDL; run make SIM=ghdl with GHDL installed)
endif
endif

TOPLEVEL = tb
COCOTB_TEST_MODULES = test
include $(shell cocotb-config --makefiles)/Makefile.sim
endif
