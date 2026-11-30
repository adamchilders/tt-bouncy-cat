/*
 * VGA timing generator: 640x480 @ 60 Hz with a 25.175 MHz pixel clock.
 *
 * A VGA monitor draws the picture one line at a time, left to right, top to
 * bottom. Each line is 800 clocks long but only the first 640 are visible;
 * the rest is "blanking" time that includes the HSYNC pulse telling the
 * monitor to start a new line. Likewise there are 525 lines per frame, of
 * which 480 are visible, plus a VSYNC pulse to start a new frame.
 *
 * Copyright (c) 2026 Adam Childers
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module hvsync_generator (
    input  wire       clk,
    input  wire       reset,
    output reg        hsync,
    output reg        vsync,
    output wire       display_on,
    output reg  [9:0] hpos,
    output reg  [9:0] vpos
);

  // Horizontal timing (in pixel clocks)
  localparam H_DISPLAY = 640;
  localparam H_FRONT   = 16;
  localparam H_SYNC    = 96;
  localparam H_BACK    = 48;
  localparam H_SYNC_START = H_DISPLAY + H_FRONT;
  localparam H_SYNC_END   = H_DISPLAY + H_FRONT + H_SYNC - 1;
  localparam H_MAX        = H_DISPLAY + H_FRONT + H_SYNC + H_BACK - 1;  // 799

  // Vertical timing (in lines)
  localparam V_DISPLAY = 480;
  localparam V_FRONT   = 10;
  localparam V_SYNC    = 2;
  localparam V_BACK    = 33;
  localparam V_SYNC_START = V_DISPLAY + V_FRONT;
  localparam V_SYNC_END   = V_DISPLAY + V_FRONT + V_SYNC - 1;
  localparam V_MAX        = V_DISPLAY + V_FRONT + V_SYNC + V_BACK - 1;  // 524

  wire hmaxxed = (hpos == H_MAX);
  wire vmaxxed = (vpos == V_MAX);

  // Horizontal counter, and the HSYNC pulse (active low for this mode)
  always @(posedge clk) begin
    if (reset) begin
      hpos  <= 0;
      hsync <= 1'b0;
    end else begin
      hsync <= (hpos >= H_SYNC_START && hpos <= H_SYNC_END);
      hpos  <= hmaxxed ? 10'd0 : hpos + 10'd1;
    end
  end

  // Vertical counter, advanced once at the end of every line
  always @(posedge clk) begin
    if (reset) begin
      vpos  <= 0;
      vsync <= 1'b0;
    end else begin
      vsync <= (vpos >= V_SYNC_START && vpos <= V_SYNC_END);
      if (hmaxxed) vpos <= vmaxxed ? 10'd0 : vpos + 10'd1;
    end
  end

  assign display_on = (hpos < H_DISPLAY) && (vpos < V_DISPLAY);

endmodule
