/*
 * Moves one square object around the 640x480 screen, once per frame.
 *
 * - In "auto" mode it keeps moving and bounces off the walls
 *   (like the yarn balls, or the cat on the title screen).
 * - Otherwise it only moves while a direction is held, and stops at walls
 *   (the cat when you're playing).
 *
 * The same module is used several times in project.v: write once, reuse!
 *
 * Copyright (c) 2026 Adam Childers
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module mover #(
    parameter       SIZE = 64,      // object width/height in pixels
    parameter [9:0] X0   = 10'd0,   // starting position...
    parameter [9:0] Y0   = 10'd0,
    parameter       DIR_X0 = 1'b1,  // ...and direction (1 = right / down)
    parameter       DIR_Y0 = 1'b1
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       load,     // jump back to the starting position
    input  wire       tick,     // move one step (once per frame)
    input  wire       auto,     // 1 = bounce around by itself
    input  wire       left, right, up, down,  // used when auto = 0
    input  wire [2:0] dx, dy,   // speed in pixels per step
    output reg  [9:0] x, y,     // top-left corner
    output wire       hit_x,    // hit a side wall this step
    output wire       hit_y     // hit the top or bottom this step
);

  localparam [9:0] X_MAX = 640 - SIZE;
  localparam [9:0] Y_MAX = 480 - SIZE;

  reg dir_x, dir_y;

  // Which way we're going this step, and whether we move at all
  wire go_x  = auto ? dir_x : (left ? 1'b0 : right ? 1'b1 : dir_x);
  wire go_y  = auto ? dir_y : (up   ? 1'b0 : down  ? 1'b1 : dir_y);
  wire move_x = auto | left | right;
  wire move_y = auto | up | down;

  // Add the step going right/down, or subtract it (add its negative)
  // going left/up. One 11-bit adder per axis; the extra top bit tells us
  // if we went past 0 (it turns negative).
  wire [10:0] step_x = go_x ? {8'b0, dx} : -{8'b0, dx};
  wire [10:0] step_y = go_y ? {8'b0, dy} : -{8'b0, dy};
  wire [10:0] sum_x  = {1'b0, x} + step_x;
  wire [10:0] sum_y  = {1'b0, y} + step_y;

  // Would this step reach a wall? Then stop exactly at the wall.
  assign hit_x = move_x && (sum_x[10] || sum_x == 0 || sum_x >= {1'b0, X_MAX});
  assign hit_y = move_y && (sum_y[10] || sum_y == 0 || sum_y >= {1'b0, Y_MAX});

  wire [9:0] next_x = hit_x ? (go_x ? X_MAX : 10'd0) : sum_x[9:0];
  wire [9:0] next_y = hit_y ? (go_y ? Y_MAX : 10'd0) : sum_y[9:0];

  always @(posedge clk) begin
    if (reset || load) begin
      x     <= X0;
      y     <= Y0;
      dir_x <= DIR_X0;
      dir_y <= DIR_Y0;
    end else if (tick) begin
      if (move_x) x <= next_x;
      if (move_y) y <= next_y;
      dir_x <= hit_x ? ~go_x : go_x;  // bounce
      dir_y <= hit_y ? ~go_y : go_y;
    end
  end

endmodule
