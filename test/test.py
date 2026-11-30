# SPDX-FileCopyrightText: © 2026 Adam Childers
# SPDX-License-Identifier: Apache-2.0

import os

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge
from cocotb.utils import get_sim_time

CLK_NS = 40  # ~25 MHz pixel clock (the real chip runs at 25.175 MHz)
LINE = 800   # clocks per screen line

# Some tests peek at or poke internal signals, which only exist by name in
# the RTL simulation, not in the gate-level one.
RTL_ONLY = os.environ.get("GATES") == "yes"

# Gamepad button order, as the Gamepad PMOD sends them
BUTTONS = ["b", "y", "select", "start", "up", "down", "left", "right", "a", "x", "l", "r"]

TITLE, PLAY, OVER = 0, 1, 2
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


async def next_frame(dut):
    """Wait until just after the once-per-frame update."""
    await RisingEdge(dut.vsync_n)


async def start_game(dut, base_ui=0):
    """Press and release START, and check the game began."""
    await send_gamepad(dut, {"start"}, base_ui)
    await next_frame(dut)
    await send_gamepad(dut, set(), base_ui)
    assert int(dut.user_project.state.value) == PLAY, "START should begin a game"


def cat_pixels(dut):
    """Top-left corner of the cat in pixels (positions are kept in 4-pixel units)."""
    game = dut.user_project
    return int(game.cat.x.value) * 4, int(game.cat.y.value) * 4


def put_on_cat(dut):
    """Grid coordinates (16 px squares) of a spot in the middle of the cat."""
    cx, cy = cat_pixels(dut)
    return (cx + 24) // 16, (cy + 24) // 16


async def tone_period_lines(dut):
    """Measure one cycle of the square wave on the audio pin, in screen lines."""
    await RisingEdge(dut.audio)
    t0 = get_sim_time("ns")
    await RisingEdge(dut.audio)
    return clocks_since(t0) / LINE


@cocotb.test()
async def test_hsync_timing(dut):
    """Each line is 800 clocks long with a 96-clock HSYNC pulse."""
    await start(dut)
    await FallingEdge(dut.hsync_n)
    t0 = get_sim_time("ns")
    await RisingEdge(dut.hsync_n)
    assert clocks_since(t0) == 96, "HSYNC pulse should be 96 clocks"
    await FallingEdge(dut.hsync_n)
    assert clocks_since(t0) == LINE, "a line should be 800 clocks"


@cocotb.test()
async def test_vsync_timing(dut):
    """Each frame is 525 lines long with a 2-line VSYNC pulse."""
    await start(dut)
    await FallingEdge(dut.vsync_n)
    t0 = get_sim_time("ns")
    await RisingEdge(dut.vsync_n)
    assert clocks_since(t0) == 2 * LINE, "VSYNC pulse should be 2 lines"
    await FallingEdge(dut.vsync_n)
    assert clocks_since(t0) == 525 * LINE, "a frame should be 525 lines"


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
async def test_title_screen_cat(dut):
    """The cat starts at (288, 208). (The pause switch keeps it still for the test.)"""
    await start(dut, ui=0b1)
    # Fur pixel: sprite row 4, column 7 (each sprite pixel is 4x4 screen pixels)
    color = await pixel_at(dut, 288 + 7 * 4 + 2, 208 + 4 * 4 + 2)
    assert color == ORANGE, f"expected orange fur, got {color:06b}"
    # Pupil: sprite row 6, column 4 is black; mirrored, column 11 too
    color = await pixel_at(dut, 288 + 4 * 4 + 2, 208 + 6 * 4 + 2)
    assert color == 0, f"expected a black pupil, got {color:06b}"
    color = await pixel_at(dut, 288 + 11 * 4 + 2, 208 + 6 * 4 + 2)
    assert color == 0, f"expected the mirrored pupil, got {color:06b}"


@cocotb.test()
async def test_title_screen_drift(dut):
    """On the title screen the cat drifts around by itself."""
    await start(dut)
    for _ in range(4):
        await next_frame(dut)
    if not RTL_ONLY:
        x, y = cat_pixels(dut)
        assert x > 288 and y > 208, "cat should drift right and down"


@cocotb.test()
async def test_audio_pin_setup(dut):
    """Only uio[7] is an output, and it's quiet until something happens."""
    await start(dut)
    assert dut.uio_oe.value == 0x80
    await ClockCycles(dut.clk, 50_000)
    assert dut.audio.value == 0


@cocotb.test(skip=RTL_ONLY)
async def test_steering(dut):
    """While playing, holding LEFT moves the cat 4 pixels (1 unit) left per frame."""
    await start(dut)
    await start_game(dut)
    game = dut.user_project
    await send_gamepad(dut, {"left"})
    await next_frame(dut)
    x = int(game.cat.x.value)
    await next_frame(dut)
    assert int(game.cat.x.value) == x - 1, "cat should move left 4 px per frame"
    await send_gamepad(dut, set())
    await next_frame(dut)
    x = int(game.cat.x.value)
    await next_frame(dut)
    assert int(game.cat.x.value) == x, "cat should stop when the D-pad is released"


@cocotb.test(skip=RTL_ONLY)
async def test_catch_fish(dut):
    """Touching the fish scores a point, refills the timer and plays a happy tune."""
    await start(dut)
    await start_game(dut)
    game = dut.user_project
    gx, gy = put_on_cat(dut)
    game.fish_gx.value = gx
    game.fish_gy.value = gy
    game.timer.value = 20
    await next_frame(dut)   # the fish is drawn (and touched) during this frame
    await next_frame(dut)   # ...and counted at the end of it
    assert int(game.score.value) == 1, "catching a fish should score a point"
    assert int(game.timer.value) == 63, "the timer should refill"
    assert int(game.state.value) == PLAY
    assert (await tone_period_lines(dut)) == 30, "first note of the happy tune (C6)"


@cocotb.test(skip=RTL_ONLY)
async def test_yarn_ends_game(dut):
    """Touching the yarn is game over, with a sad tune."""
    await start(dut)
    await start_game(dut)
    game = dut.user_project
    cx, cy = cat_pixels(dut)
    game.yarn_move.x.value = (cx + 24) // 4
    game.yarn_move.y.value = (cy + 24) // 4
    await next_frame(dut)
    await next_frame(dut)
    assert int(game.state.value) == OVER, "touching the yarn should end the game"
    assert (await tone_period_lines(dut)) == 40, "first note of the sad tune (G5)"


@cocotb.test(skip=RTL_ONLY)
async def test_timer_runs_out(dut):
    """If the timer reaches zero it's game over; START then begins a new game."""
    await start(dut)
    await start_game(dut)
    game = dut.user_project
    game.timer.value = 0
    await next_frame(dut)
    await next_frame(dut)
    assert int(game.state.value) == OVER, "running out of time should end the game"
    await start_game(dut)
    assert int(game.score.value) == 0, "a new game starts from zero"


@cocotb.test(skip=RTL_ONLY)
async def test_mute(dut):
    """With ui[7] set, catching a fish stays silent."""
    mute = 0b1000_0000
    await start(dut, ui=mute)
    await start_game(dut, base_ui=mute)
    game = dut.user_project
    gx, gy = put_on_cat(dut)
    game.fish_gx.value = gx
    game.fish_gy.value = gy
    await next_frame(dut)
    await next_frame(dut)
    assert int(game.snd_time.value) > 0, "a sound should be playing (silently)"
    for _ in range(50_000):
        await FallingEdge(dut.clk)
        assert dut.audio.value == 0
