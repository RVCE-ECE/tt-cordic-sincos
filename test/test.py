# SPDX-FileCopyrightText: © 2026 RV College of Engineering
# SPDX-License-Identifier: Apache-2.0
#
# cocotb verification of tt_um_rvce_cordic (CORDIC sine/cosine generator).
#
# Two independent checks for every one of the 256 input angles:
#   1. bit-exact against a Python model of the same fixed-point algorithm
#   2. accuracy against the true math.sin / math.cos (within 1.5 LSB, 1 LSB = 1/127)

import math

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

START, SEL, SWEEP = 1, 2, 4
ATAN = [8192, 4836, 2555, 1297, 651, 326, 163, 81, 41, 20, 10, 5]
K_INIT = 2487


# ---------------------------------------------------------------------------
# Reference model (bit-exact)
# ---------------------------------------------------------------------------
def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


def cordic_model(angle8):
    a = angle8 << 8
    fold = ((a >> 15) ^ (a >> 14)) & 1
    z = s16(a - 0x8000 if fold else a)
    x, y = K_INIT, 0
    for i, t in enumerate(ATAN):
        xs, ys = x >> i, y >> i   # Python >> on ints is arithmetic, like >>>
        if z >= 0:
            x, y, z = s16(x - ys), s16(y + xs), s16(z - t)
        else:
            x, y, z = s16(x + ys), s16(y - xs), s16(z + t)
    if fold:
        x, y = s16(-x), s16(-y)
    return x, y  # cos, sin  (4096 = 1.0)


def to8(v):
    r = (v + 16) >> 5
    return max(-127, min(127, r))


def model8(angle8):
    c, s = cordic_model(angle8)
    return to8(s), to8(c)


def signed8(v):
    return v - 256 if v & 0x80 else v


# ---------------------------------------------------------------------------
# DUT helpers
# ---------------------------------------------------------------------------
async def reset_dut(dut):
    cocotb.start_soon(Clock(dut.clk, 100, unit="ns").start())  # 10 MHz
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 5)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1
    await FallingEdge(dut.clk)


def flags(dut):
    u = int(dut.uio_out.value)
    return (u >> 4) & 1, (u >> 5) & 1, (u >> 6) & 3  # done, busy, quadrant


async def compute(dut, angle):
    """Start one calculation, return (sin8, cos8, clocks until DONE)."""
    dut.ui_in.value = angle
    dut.uio_in.value = START
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0
    clocks = 0
    while True:
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
        clocks += 1
        done, busy, _ = flags(dut)
        if done:
            break
        assert clocks < 40, "DONE never came"
    s = signed8(int(dut.uo_out.value))
    dut.uio_in.value = SEL
    await FallingEdge(dut.clk)
    c = signed8(int(dut.uo_out.value))
    dut.uio_in.value = 0
    return s, c, clocks


# ---------------------------------------------------------------------------
# Tests
# ---------------------------------------------------------------------------
@cocotb.test()
async def test_reset_state(dut):
    await reset_dut(dut)
    assert int(dut.uo_out.value) == 0
    assert int(dut.uio_oe.value) == 0b1111_0000
    done, busy, _ = flags(dut)
    assert (done, busy) == (0, 0)


@cocotb.test()
async def test_key_angles(dut):
    """0, 90, 180 and 270 degrees give exact +/-127 and 0."""
    await reset_dut(dut)
    for angle, exp_s, exp_c in [(0, 0, 127), (64, 127, 0), (128, 0, -127), (192, -127, 0)]:
        s, c, _ = await compute(dut, angle)
        assert abs(s - exp_s) <= 1 and abs(c - exp_c) <= 1, (angle, s, c)


@cocotb.test()
async def test_all_256_angles(dut):
    """Every angle: bit-exact vs model, within 1.5 LSB of true sin/cos, 12 clocks."""
    await reset_dut(dut)
    worst = 0.0
    for angle in range(256):
        s, c, clocks = await compute(dut, angle)
        assert (s, c) == model8(angle), (angle, (s, c), model8(angle))
        theta = angle * 2 * math.pi / 256
        es, ec = s - 127 * math.sin(theta), c - 127 * math.cos(theta)
        worst = max(worst, abs(es), abs(ec))
        assert abs(es) <= 1.5 and abs(ec) <= 1.5, (angle, s, c)
        assert clocks == 12, clocks
    dut._log.info(f"worst error vs math.sin/cos: {worst:.2f} LSB (1 LSB = 1/127)")


@cocotb.test()
async def test_full_precision_in_model(dut):
    """The internal 12-bit result is accurate to ~0.1%: checked on the model,
    which the previous test proved identical to the chip."""
    worst = 0.0
    for angle in range(256):
        c, s = cordic_model(angle)
        theta = angle * 2 * math.pi / 256
        worst = max(worst, abs(s / 4096 - math.sin(theta)), abs(c / 4096 - math.cos(theta)))
    dut._log.info(f"internal worst error: {worst:.5f}")
    assert worst < 0.002


@cocotb.test()
async def test_start_while_busy_ignored(dut):
    await reset_dut(dut)
    dut.ui_in.value = 32                     # 45 degrees
    dut.uio_in.value = START
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0
    await ClockCycles(dut.clk, 3)
    await FallingEdge(dut.clk)
    assert flags(dut)[1] == 1                # busy
    dut.ui_in.value = 100                    # new angle + START while busy
    dut.uio_in.value = START
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0
    await ClockCycles(dut.clk, 20)
    await FallingEdge(dut.clk)
    s = signed8(int(dut.uo_out.value))
    assert s == model8(32)[0]                # still the 45-degree result


@cocotb.test()
async def test_sweep_mode_makes_sine_wave(dut):
    """SWEEP=1: the chip steps the angle itself; uo traces one full sine period."""
    await reset_dut(dut)
    dut.uio_in.value = SWEEP
    seen = []
    while len(seen) < 256:
        await RisingEdge(dut.clk)
        await FallingEdge(dut.clk)
        done, _, quad = flags(dut)
        if done:
            seen.append(signed8(int(dut.uo_out.value)))
    assert seen == [model8(a)[0] for a in range(256)]
    assert max(seen) == 127 and min(seen) == -127
