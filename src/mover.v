/*
 * Moves one object around the screen in steps of 4 pixels.
 *
 * Positions are counted in 4-pixel units (x = 1 means 4 pixels from the
 * left), so each step just adds or subtracts 1. That needs far less chip
 * area than pixel-exact movement. How fast something moves is set by how
 * often `step_x` / `step_y` are pulsed.
 *
 * - In "auto" mode it keeps going and bounces off the walls
 *   (the yarn, and the cat on the title screen).
 * - Otherwise it only moves while a direction is held, and stops at walls
 *   (the cat when you're playing).
 *
 * The same module is used twice in project.v: write once, reuse!
 *
 * Copyright (c) 2026 Adam Childers
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module mover #(
    parameter [7:0] X_MAX  = 8'd144,  // furthest right/down, in 4-pixel units
    parameter [6:0] Y_MAX  = 7'd104,  //   (screen size minus object size) / 4
    parameter [7:0] X0     = 8'd0,    // starting position
    parameter [6:0] Y0     = 7'd0,
    parameter       DIR_X0 = 1'b1,    // starting direction (1 = right / down)
    parameter       DIR_Y0 = 1'b1
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       load,     // jump back to the starting position
    input  wire       step_x,   // time to take a step sideways
    input  wire       step_y,   // time to take a step up/down
    input  wire       auto,     // 1 = bounce around by itself
    input  wire       left, right, up, down,  // used when auto = 0
    output reg  [7:0] x,
    output reg  [6:0] y
);

  reg dir_x, dir_y;

  // Which way we're going, and whether we move at all
  wire go_x   = auto ? dir_x : (left ? 1'b0 : right ? 1'b1 : dir_x);
  wire go_y   = auto ? dir_y : (up   ? 1'b0 : down  ? 1'b1 : dir_y);
  wire move_x = step_x && (auto || left || right);
  wire move_y = step_y && (auto || up || down);

  // Already touching the wall we're heading for?
  wire at_wall_x = go_x ? (x == X_MAX) : (x == 0);
  wire at_wall_y = go_y ? (y == Y_MAX) : (y == 0);

  always @(posedge clk) begin
    if (reset || load) begin
      x     <= X0;
      y     <= Y0;
      dir_x <= DIR_X0;
      dir_y <= DIR_Y0;
    end else begin
      if (move_x) begin
        if (!at_wall_x) x <= x + (go_x ? 8'd1 : 8'hFF);  // +1 or -1
        dir_x <= (at_wall_x && auto) ? ~go_x : go_x;     // bounce
      end
      if (move_y) begin
        if (!at_wall_y) y <= y + (go_y ? 7'd1 : 7'h7F);
        dir_y <= (at_wall_y && auto) ? ~go_y : go_y;
      end
    end
  end

endmodule
