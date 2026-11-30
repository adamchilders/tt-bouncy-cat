# Makefile
# See https://docs.cocotb.org/en/stable/quickstart.html for more info

# defaults
SIM ?= icarus
FST ?= -fst # Use more efficient FST format
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = project.v hvsync_generator.v gamepad_pmod.v mover.v yarn.v

ifneq ($(GATES),yes)

# RTL simulation:
SIM_BUILD				= sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))

else

# Gate level simulation:
SIM_BUILD				= sim_build/gl
COMPILE_ARGS    += -DGL_TEST
COMPILE_ARGS    += -DFUNCTIONAL
COMPILE_ARGS    += -DUSE_POWER_PINS
COMPILE_ARGS    += -DSIM
COMPILE_ARGS    += -DUNIT_DELAY=\#1
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/primitives.v
VERILOG_SOURCES += $(PDK_ROOT)/sky130A/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v

# this gets copied in by the GDS action workflow
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

endif

# Allow sharing configuration between design and testbench via `include`:
COMPILE_ARGS 		+= -I$(SRC_DIR)

# Include the testbench sources:
VERILOG_SOURCES += $(PWD)/tb.v
TOPLEVEL = tb

# List test modules to run, separated by commas and without the .py suffix:
COCOTB_TEST_MODULES = test

# include cocotb's make rules to take care of the simulator setup
include $(shell cocotb-config --makefiles)/Makefile.sim

# "Virtual monitor": render frames of VGA output to output/frame_ui<UI>.png/.gif
# Pick the input switches and frame count with e.g. `make render UI=0x02 FRAMES=30`
# Add ARGS=+play to have a robot player start a game and chase the fish
UI ?= 0x00
FRAMES ?= 4
PYTHON ?= python3
.PHONY: render
render:
	mkdir -p output
	iverilog -g2012 -o output/vga_render_$(UI) -Pvga_render_tb.FRAMES=$(FRAMES) \
		-Pvga_render_tb.UI=$$(( $(UI) )) vga_render_tb.v $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
	cd output && vvp -n vga_render_$(UI) +out=frames_$(UI).bin $(ARGS) > /dev/null
	$(PYTHON) render.py output/frames_$(UI).bin output/frame_ui$(UI)
