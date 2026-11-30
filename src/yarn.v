/*
 * A ball of yarn that bounces around by itself.
 *
 * To save chip area its position is kept in 4-pixel steps: x counts
 * 0..156 and y counts 0..116 (that's 0..624 and 0..464 in pixels).
 * Moving only ever adds or subtracts 1, which needs far less logic than
 * the cat's pixel-exact mover. Speed is set by how often `step_x` and
 * `step_y` are pulsed.
 *
 * It also answers "is the yarn at this pixel?" for the screen drawing.
 *
 * Copyright (c) 2026 Adam Childers
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module yarn #(
    parameter [7:0] X0 = 8'd4,    // starting position (in 4-pixel units)
    parameter [6:0] Y0 = 7'd10,
    parameter       DIR_X0 = 1'b1,
    parameter       DIR_Y0 = 1'b1
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       load,       // jump back to the starting position
    input  wire       step_x,     // move one unit sideways
    input  wire       step_y,     // move one unit up/down
    input  wire [9:0] hpos,
    input  wire [9:0] vpos,
    output wire       pixel,      // 1 if the yarn covers (hpos, vpos)
    output reg  [7:0] x,          // position, in 4-pixel units
    output reg  [6:0] y
);

  localparam [7:0] X_MAX = 8'd156;  // (640 - 16) / 4
  localparam [6:0] Y_MAX = 7'd116;  // (480 - 16) / 4

  reg       dir_x, dir_y;

  always @(posedge clk) begin
    if (reset || load) begin
      x     <= X0;
      y     <= Y0;
      dir_x <= DIR_X0;
      dir_y <= DIR_Y0;
    end else begin
      if (step_x) begin
        x <= x + (dir_x ? 8'd1 : 8'hFF);
        if (dir_x ? (x == X_MAX - 1) : (x == 8'd1)) dir_x <= ~dir_x;
      end
      if (step_y) begin
        y <= y + (dir_y ? 7'd1 : 7'h7F);
        if (dir_y ? (y == Y_MAX - 1) : (y == 7'd1)) dir_y <= ~dir_y;
      end
    end
  end

  // Where are we inside the 16x16 ball? (in 4-pixel units, then pixels)
  wire [7:0] rx = hpos[9:2] - x;
  wire [7:0] ry = vpos[9:2] - {1'b0, y};
  wire       in_box = (rx[7:2] == 0) && (ry[7:2] == 0);

  // 8x8 picture drawn 2x bigger, 1 bit per pixel
  reg [7:0] bits;
  always @(*) begin
    case ({ry[1:0], vpos[1]})
      3'd0: bits = 8'b00111100;
      3'd1: bits = 8'b01111110;
      3'd2: bits = 8'b11011111;
      3'd3: bits = 8'b11101111;
      3'd4: bits = 8'b11110111;
      3'd5: bits = 8'b11111011;
      3'd6: bits = 8'b01111110;
      3'd7: bits = 8'b00111100;
    endcase
  end

  assign pixel = in_box && bits[~{rx[1:0], hpos[1]}];

endmodule
