/*
 * Copyright (c) 2026 RV College of Engineering
 * SPDX-License-Identifier: Apache-2.0
 *
 * tt_um_rvce_cordic
 * CORDIC sine/cosine generator for Tiny Tapeout.
 *
 * Pin map
 *   ui_in[7:0]  ANGLE        0..255 = 0..358.6 deg (1.40625 deg per step)
 *   uio[0]      START  (in)  rising edge starts a calculation (12 clocks)
 *   uio[1]      SEL    (in)  0 = uo shows sin, 1 = uo shows cos
 *   uio[2]      SWEEP  (in)  1 = auto mode: angle counts up by itself,
 *                            a new result every 16 clocks (sine-wave generator)
 *   uio[4]      DONE   (out) one-clock pulse when a new result is ready
 *   uio[5]      BUSY   (out) calculation in progress
 *   uio[7:6]    QUAD   (out) quadrant of the current angle
 *   uo_out[7:0] RESULT       signed 8-bit, 127 = +1.0, -127 = -1.0
 */

`default_nettype none

module tt_um_rvce_cordic (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock
    input  wire       rst_n     // reset_n - low to reset
);

  wire rst   = ~rst_n;
  wire sel   = uio_in[1];
  wire sweep = uio_in[2];

  // START rising-edge detect
  reg start_q;
  always @(posedge clk) start_q <= rst ? 1'b0 : uio_in[0];
  wire start_manual = uio_in[0] & ~start_q;

  // sweep mode: free-running angle counter, one step every 16 clocks
  reg [3:0] tick;
  reg [7:0] sweep_angle;
  always @(posedge clk) begin
    if (rst) begin
      tick        <= 4'd0;
      sweep_angle <= 8'd0;
    end else if (sweep) begin
      tick <= tick + 4'd1;
      if (tick == 4'd15) sweep_angle <= sweep_angle + 8'd1;
    end
  end
  wire start_sweep = sweep & (tick == 4'd0);

  wire [7:0] angle8 = sweep ? sweep_angle : ui_in;
  wire       start  = sweep ? start_sweep : start_manual;

  wire signed [15:0] c, s;
  wire               busy, done;

  cordic_sincos u_cordic (
      .clk    (clk),
      .rst    (rst),
      .start  (start),
      .angle  ({angle8, 8'h00}),
      .cos_out(c),
      .sin_out(s),
      .busy   (busy),
      .done   (done)
  );

  // 4096 = 1.0  ->  8-bit result with 127 = 1.0: round(v / 32), saturate to +/-127
  function [7:0] to8(input signed [15:0] v);
    reg signed [15:0] r;
    begin
      r = (v + 16'sd16) >>> 5;
      if (r > 16'sd127)       to8 = 8'd127;
      else if (r < -16'sd127) to8 = 8'h81;
      else                    to8 = r[7:0];
    end
  endfunction

  wire signed [15:0] chosen = sel ? c : s;
  assign uo_out  = to8(chosen);
  assign uio_out = {angle8[7:6], busy, done, 4'b0000};
  assign uio_oe  = 8'b1111_0000;

  wire _unused = &{ena, uio_in[7:3], 1'b0};

endmodule
