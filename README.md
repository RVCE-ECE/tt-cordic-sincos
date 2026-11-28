![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# CORDIC Sine/Cosine Generator

A Tiny Tapeout project from RV College of Engineering (ECE). An 8-bit angle goes in, and signed 8-bit **sin** and **cos** come out, computed with the **CORDIC** algorithm using only shifts and adds (no multiplier). It runs 12 iterations, one per clock, in one 1x1 tile.

- Top module: `tt_um_rvce_cordic`
- Sources: `src/cordic.v` (CORDIC core), `src/project.v` (pins, START edge detect, sweep mode, output rounding)
- Accuracy: worst error 1.47 LSB on the 8-bit output; 0.12% on the internal 12-bit result
- Sweep mode turns the chip into a sine-wave generator
- Full description, pin map and test steps: [docs/info.md](docs/info.md)

## How CORDIC works (one picture)

```
start (0.607, 0) --rotate ±45°--> --rotate ±26.6°--> --rotate ±14.0°--> ... 12 steps --> (cos θ, sin θ)
each step:  x' = x ∓ (y >> i)   y' = y ± (x >> i)   z' = z ∓ atan(2^-i)
```

## Verification

`test/test.py` (cocotb + Icarus Verilog), 6 tests:

- all 256 angles bit-exact against a Python fixed-point model, and within 1.5 LSB of the true `math.sin` / `math.cos`
- exact values at 0°, 90°, 180° and 270°
- 12-clock latency, START ignored while busy
- sweep mode produces one full sine period

```sh
cd test
pip install -r requirements.txt
make
```

## Interface

| Pin | Function |
|---|---|
| `ui_in[7:0]` | ANGLE: 0..255 = 0..358.6 degrees |
| `uo_out[7:0]` | Signed result, 127 = +1.0 (sin or cos) |
| `uio_in[0]` | START: rising edge starts a calculation |
| `uio_in[1]` | SEL: 0 = sin, 1 = cos |
| `uio_in[2]` | SWEEP: 1 = angle steps automatically (sine-wave generator) |
| `uio_out[4]` | DONE: one-clock pulse when a result is ready |
| `uio_out[5]` | BUSY |
| `uio_out[7:6]` | Quadrant of the angle |

## Repository layout

- `src/project.v`: Tiny Tapeout wrapper (pins)
- `src/cordic.v`: the CORDIC core
- `test/`: cocotb testbench (`cd test && make`)
- `info.yaml`: Tiny Tapeout project metadata and pinout
- `docs/info.md`: datasheet text

## Build

The GitHub Actions in `.github/workflows` harden the design with [LibreLane](https://www.zerotoasiccourse.com/terminology/librelane/) and run the tests. To build locally, see the [local hardening guide](https://www.tinytapeout.com/guides/local-hardening/).

## What is Tiny Tapeout?

Tiny Tapeout is an educational project that makes it easier and cheaper than ever to get digital and analog designs manufactured on a real chip. See https://tinytapeout.com.
