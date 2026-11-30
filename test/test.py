# SPDX-FileCopyrightText: © 2026 Adam Childers
# SPDX-License-Identifier: Apache-2.0

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge
from cocotb.utils import get_sim_time

CLK_NS = 40  # ~25 MHz pixel clock (the real chip runs at 25.175 MHz)

# Some tests peek at or poke internal signals, which only exist by name in
# the RTL simulation, not in the gate-level one.
RTL_ONLY = os.environ.get("GATES") == "yes"

# Gamepad button order, as the Gamepad PMOD sends them
BUTTONS = ["b", "y", "select", "start", "up", "down", "left", "right", "a", "x", "l", "r"]

ORANGE = 0b11_10_00


async def start(dut, ui=0):
    cocotb.start_soon(Clock(dut.clk, CLK_NS, unit="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = ui
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1


def clocks_since(t0):
    return round((get_sim_time("ns") - t0) / CLK_NS)


async def pixel_at(dut, x, y):
    """Wait for the next frame and return the color drawn at (x, y)."""
    await RisingEdge(dut.vsync_n)          # end of VSYNC
    for _ in range(32 + y):                 # back porch + lines above y
        await RisingEdge(dut.hsync_n)
    await ClockCycles(dut.clk, 48 + x, rising=True)  # back porch + x
    await FallingEdge(dut.clk)
    return int(dut.rgb.value)


async def send_gamepad(dut, pressed, base_ui=0):
    """Act like the Gamepad PMOD: shift out 12 button bits, then latch."""
    bits = [1 if name in pressed else 0 for name in BUTTONS]
    for bit in bits:
        dut.ui_in.value = base_ui | (bit << 6)               # data
        await ClockCycles(dut.clk, 4)
        dut.ui_in.value = base_ui | (bit << 6) | (1 << 5)    # clock high
        await ClockCycles(dut.clk, 4)
    dut.ui_in.value = base_ui | (1 << 4)                     # latch
    await ClockCycles(dut.clk, 4)
    dut.ui_in.value = base_ui
    await ClockCycles(dut.clk, 4)


@cocotb.test()
async def test_hsync_timing(dut):
    """Each line is 800 clocks long with a 96-clock HSYNC pulse."""
    await start(dut)
    await FallingEdge(dut.hsync_n)
    t0 = get_sim_time("ns")
    await RisingEdge(dut.hsync_n)
    assert clocks_since(t0) == 96, "HSYNC pulse should be 96 clocks"
    await FallingEdge(dut.hsync_n)
    assert clocks_since(t0) == 800, "a line should be 800 clocks"


@cocotb.test()
async def test_vsync_timing(dut):
    """Each frame is 525 lines long with a 2-line VSYNC pulse."""
    await start(dut)
    await FallingEdge(dut.vsync_n)
    t0 = get_sim_time("ns")
    await RisingEdge(dut.vsync_n)
    assert clocks_since(t0) == 2 * 800, "VSYNC pulse should be 2 lines"
    await FallingEdge(dut.vsync_n)
    assert clocks_since(t0) == 525 * 800, "a frame should be 525 lines"


@cocotb.test()
async def test_black_during_blanking(dut):
    """Monitors need the color pins to be black outside the visible area."""
    await start(dut)
    for _ in range(5):
        await FallingEdge(dut.hsync_n)
        for _ in range(96):
            await FallingEdge(dut.clk)
            assert dut.rgb.value == 0, "color must be black during HSYNC"


@cocotb.test()
async def test_cat_is_drawn(dut):
    """After the first frame the cat is at (102, 61); its fur starts out orange."""
    await start(dut)
    # Fur pixel: sprite row 4, column 7 (each sprite pixel is 4x4 screen pixels)
    color = await pixel_at(dut, 102 + 7 * 4 + 1, 61 + 4 * 4 + 1)
    assert color == ORANGE, f"expected orange fur, got {color:06b}"
    # Pupil: sprite row 6, column 4 is black
    color = await pixel_at(dut, 104 + 4 * 4 + 1, 62 + 6 * 4 + 1)
    assert color == 0, f"expected a black pupil, got {color:06b}"


@cocotb.test()
async def test_audio_pin_setup(dut):
    """Only uio[7] is an output, and it's quiet until something happens."""
    await start(dut)
    assert dut.uio_oe.value == 0x80
    await ClockCycles(dut.clk, 50_000)
    assert dut.audio.value == 0


@cocotb.test(skip=RTL_ONLY)
async def test_gamepad_steering(dut):
    """Holding LEFT on the gamepad turns the cat around."""
    await start(dut)
    cat = dut.user_project
    assert cat.dir_x.value == 1, "cat should start out heading right"
    await send_gamepad(dut, {"left"})
    await RisingEdge(dut.vsync_n)  # a frame tick happens just before VSYNC
    assert cat.dir_x.value == 0, "LEFT should make the cat head left"
    x = int(cat.spr_x.value)
    await RisingEdge(dut.vsync_n)
    assert int(cat.spr_x.value) == x - 2, "cat should now move left 2 px per frame"


@cocotb.test(skip=RTL_ONLY)
async def test_gamepad_b_changes_color(dut):
    """Pressing B changes the cat from orange to yellow."""
    await start(dut)
    await send_gamepad(dut, {"b"})
    await RisingEdge(dut.vsync_n)
    await send_gamepad(dut, set())  # release
    color = await pixel_at(dut, 104 + 7 * 4 + 1, 62 + 4 * 4 + 1)
    assert color == 0b11_11_00, f"expected yellow fur, got {color:06b}"


@cocotb.test(skip=RTL_ONLY)
async def test_corner_jingle(dut):
    """Hitting a corner plays the jingle, which starts on a C6 (~1047 Hz)."""
    await start(dut, ui=0b1000)            # turbo
    cat = dut.user_project
    await ClockCycles(dut.clk, 1)
    cat.spr_x.value = 571                  # one turbo step from the corner
    cat.spr_y.value = 413
    await RisingEdge(dut.audio)
    t0 = get_sim_time("ns")
    await RisingEdge(dut.audio)
    period = clocks_since(t0)
    assert period == 2 * (12022 + 1), f"unexpected tone period {period}"
    assert int(cat.party.value) > 0, "the background should be partying"


@cocotb.test(skip=RTL_ONLY)
async def test_mute(dut):
    """With ui[7] set, the corner jingle stays silent."""
    await start(dut, ui=0b1000_1000)       # turbo + mute
    cat = dut.user_project
    await ClockCycles(dut.clk, 1)
    cat.spr_x.value = 571
    cat.spr_y.value = 413
    await RisingEdge(dut.vsync_n)
    assert int(cat.snd_time.value) > 0, "a sound should be playing (silently)"
    for _ in range(50_000):
        await FallingEdge(dut.clk)
        assert dut.audio.value == 0
