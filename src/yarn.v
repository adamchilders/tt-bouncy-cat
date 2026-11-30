/*
 * Draws a 16x16 ball of yarn: answers "is the yarn at this pixel?"
 * Its position (x, y) is in 4-pixel units, as kept by mover.v.
 *
 * Copyright (c) 2026 Adam Childers
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module yarn (
    input  wire [9:0] hpos,
    input  wire [9:0] vpos,
    input  wire [7:0] x,
    input  wire [6:0] y,
    output wire       pixel   // 1 if the yarn covers (hpos, vpos)
);

  // Where are we inside the ball? (in 4-pixel units)
  wire [7:0] rx = hpos[9:2] - x;
  wire [7:0] ry = vpos[9:2] - {1'b0, y};
  wire       in_box = (rx[7:2] == 0) && (ry[7:2] == 0);  // 4 units = 16 pixels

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
