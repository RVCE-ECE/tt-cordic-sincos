/*
 * Copyright (c) 2026 RV College of Engineering
 * SPDX-License-Identifier: Apache-2.0
 *
 * cordic.v
 * Iterative CORDIC in rotation mode: angle -> (cos, sin), shifts and adds only.
 *
 * Angle format : 16-bit binary angle, 65536 = 360 degrees
 * x, y format  : signed 16-bit, 4096 = 1.0
 *
 * 1. Quadrant fold: CORDIC only converges for |angle| < ~99.7 deg, so angles in
 *    the 2nd/3rd quadrant are rotated by 180 deg and the result is negated.
 * 2. Start at (x, y) = (K, 0) with K = 0.60725 (pre-compensates the CORDIC gain).
 * 3. 12 iterations, one per clock. In iteration i, rotate by +/- atan(2^-i):
 *      d = sign(z)
 *      x' = x - d * (y >>> i)
 *      y' = y + d * (x >>> i)
 *      z' = z - d * atan(2^-i)
 * 4. After 12 iterations x = cos(angle), y = sin(angle).
 */

`default_nettype none

module cordic_sincos (
    input  wire               clk,
    input  wire               rst,
    input  wire               start,     // single-cycle strobe, ignored while busy
    input  wire        [15:0] angle,
    output reg  signed [15:0] cos_out,
    output reg  signed [15:0] sin_out,
    output wire               busy,
    output reg                done       // one-cycle strobe when results update
);

  localparam signed [15:0] K_INIT = 16'sd2487;   // 0.60725 * 4096
  localparam [3:0]         ITERS  = 4'd12;

  // atan(2^-i) in binary-angle units (65536 = 360 deg)
  function [15:0] atan_lut(input [3:0] i);
    case (i)
      4'd0:  atan_lut = 16'd8192;   // 45.000 deg
      4'd1:  atan_lut = 16'd4836;   // 26.565 deg
      4'd2:  atan_lut = 16'd2555;   // 14.036 deg
      4'd3:  atan_lut = 16'd1297;   //  7.125 deg
      4'd4:  atan_lut = 16'd651;    //  3.576 deg
      4'd5:  atan_lut = 16'd326;    //  1.790 deg
      4'd6:  atan_lut = 16'd163;    //  0.895 deg
      4'd7:  atan_lut = 16'd81;     //  0.448 deg
      4'd8:  atan_lut = 16'd41;     //  0.224 deg
      4'd9:  atan_lut = 16'd20;     //  0.112 deg
      4'd10: atan_lut = 16'd10;     //  0.056 deg
      default: atan_lut = 16'd5;    //  0.028 deg
    endcase
  endfunction

  reg signed [15:0] x, y, z;
  reg        [3:0]  iter;
  reg               running;
  reg               negate;

  assign busy = running;

  // quadrant fold: 2nd and 3rd quadrant (top bits 01 or 10) -> subtract 180 deg
  wire        fold   = angle[15] ^ angle[14];
  wire [15:0] z_init = fold ? (angle - 16'h8000) : angle;

  wire               d      = ~z[15];         // 1: z >= 0, rotate counter-clockwise
  wire signed [15:0] x_sh   = x >>> iter;
  wire signed [15:0] y_sh   = y >>> iter;
  wire signed [15:0] step_z = $signed(atan_lut(iter));

  always @(posedge clk) begin
    if (rst) begin
      x       <= 16'sd0;
      y       <= 16'sd0;
      z       <= 16'sd0;
      iter    <= 4'd0;
      running <= 1'b0;
      negate  <= 1'b0;
      cos_out <= 16'sd0;
      sin_out <= 16'sd0;
      done    <= 1'b0;
    end else begin
      done <= 1'b0;
      if (!running) begin
        if (start) begin
          x       <= K_INIT;
          y       <= 16'sd0;
          z       <= $signed(z_init);
          iter    <= 4'd0;
          negate  <= fold;
          running <= 1'b1;
        end
      end else begin
        if (d) begin
          x <= x - y_sh;
          y <= y + x_sh;
          z <= z - step_z;
        end else begin
          x <= x + y_sh;
          y <= y - x_sh;
          z <= z + step_z;
        end
        if (iter == ITERS - 4'd1) begin
          running <= 1'b0;
          done    <= 1'b1;
          // results of this final iteration, folded back if needed
          cos_out <= negate ? -(d ? x - y_sh : x + y_sh) : (d ? x - y_sh : x + y_sh);
          sin_out <= negate ? -(d ? y + x_sh : y - x_sh) : (d ? y + x_sh : y - x_sh);
        end
        iter <= iter + 4'd1;
      end
    end
  end

endmodule
