/*
 * Bouncy Cat: a VGA demo for Tiny Tapeout.
 *
 * A pixel-art cat face bounces around the screen over an animated
 * background. It changes color and beeps every time it hits an edge, and if
 * it ever lands exactly in a corner the screen flashes and a jingle plays.
 * Plug in a gamepad to steer it.
 *
 * Video goes to a Tiny VGA PMOD (2 bits per color = 64 colors) on uo_out.
 * Sound goes to a Tiny Tapeout Audio PMOD on uio[7].
 * A SNES-style controller connects through the Gamepad PMOD on ui_in[6:4].
 *
 * Switches (ui_in):
 *   [0]   pause the animation
 *   [2:1] background pattern: 0 rainbow, 1 xor, 2 checkers, 3 copper bars
 *   [3]   turbo (faster bouncing)
 *   [6:4] Gamepad PMOD (data, clock, latch)
 *   [7]   mute
 *
 * Gamepad:
 *   D-pad  steer: sets which way the cat is heading
 *   A      turbo (while held)
 *   B      change color
 *   SELECT next background
 *   START  pause / unpause
 *
 * Copyright (c) 2026 Adam Childers
 * SPDX-License-Identifier: Apache-2.0
 */

`default_nettype none

module tt_um_adamchilders_bouncy_cat (
    input  wire [7:0] ui_in,    // Dedicated inputs
    output wire [7:0] uo_out,   // Dedicated outputs
    input  wire [7:0] uio_in,   // IOs: Input path
    output wire [7:0] uio_out,  // IOs: Output path
    output wire [7:0] uio_oe,   // IOs: Enable path (active high: 0=input, 1=output)
    input  wire       ena,      // always 1 when the design is powered, so you can ignore it
    input  wire       clk,      // clock (25.175 MHz pixel clock)
    input  wire       rst_n     // reset_n - low to reset
);

  wire reset = ~rst_n;

  // ---------------------------------------------------------------------
  // Gamepad. With no controller plugged in, every button reads as 0.
  // ---------------------------------------------------------------------
  wire gp_b, gp_y, gp_select, gp_start, gp_up, gp_down, gp_left, gp_right;
  wire gp_a, gp_x, gp_l, gp_r, gp_present;

  gamepad_pmod_single gamepad (
      .rst_n     (rst_n),
      .clk       (clk),
      .pmod_data (ui_in[6]),
      .pmod_clk  (ui_in[5]),
      .pmod_latch(ui_in[4]),
      .b         (gp_b),
      .y         (gp_y),
      .select    (gp_select),
      .start     (gp_start),
      .up        (gp_up),
      .down      (gp_down),
      .left      (gp_left),
      .right     (gp_right),
      .a         (gp_a),
      .x         (gp_x),
      .l         (gp_l),
      .r         (gp_r),
      .is_present(gp_present)
  );

  // ---------------------------------------------------------------------
  // VGA timing
  // ---------------------------------------------------------------------
  wire       hsync, vsync, display_on;
  wire [9:0] hpos, vpos;

  hvsync_generator vga (
      .clk       (clk),
      .reset     (reset),
      .hsync     (hsync),
      .vsync     (vsync),
      .display_on(display_on),
      .hpos      (hpos),
      .vpos      (vpos)
  );

  // One pulse per frame, right after the last visible line has been drawn.
  // That's when it's safe to move things without tearing the picture.
  wire frame_tick = (hpos == 10'd0) && (vpos == 10'd480);

  // ---------------------------------------------------------------------
  // Animation state, updated once per frame
  // ---------------------------------------------------------------------
  localparam SPR_SIZE = 64;                 // 16x16 art drawn 4x bigger
  localparam X_MAX    = 640 - SPR_SIZE;     // 576
  localparam Y_MAX    = 480 - SPR_SIZE;     // 416

  reg [9:0] frame;        // frame counter, drives the background animation
  reg [9:0] spr_x, spr_y; // top-left corner of the cat
  reg       dir_x, dir_y; // 1 = moving right / down
  reg [2:0] color_idx;    // which palette color the cat is
  reg [5:0] party;        // counts down after a perfect corner hit
  reg       paused;       // toggled by START
  reg [1:0] bg_offset;    // bumped by SELECT
  reg       prev_b, prev_select, prev_start;  // last frame's buttons

  // Sound state (see the sound section below)
  reg [4:0] snd_time;     // frames left to play
  reg       snd_jingle;   // 1 = corner jingle, 0 = wall beep
  reg       snd_high;     // wall beep pitch: 1 = top/bottom wall, 0 = sides

  wire       pause   = ui_in[0] ^ paused;
  wire [1:0] bg_mode = ui_in[2:1] + bg_offset;
  wire       turbo   = ui_in[3] | gp_a;
  wire       mute    = ui_in[7];

  // A button counts as "pressed" on the first frame it's held down
  wire press_b      = gp_b & ~prev_b;
  wire press_select = gp_select & ~prev_select;
  wire press_start  = gp_start & ~prev_start;

  wire [9:0] dx = turbo ? 10'd5 : 10'd2;
  wire [9:0] dy = turbo ? 10'd3 : 10'd1;

  // Where the cat would go next, and whether it hits a wall doing so
  wire       hit_x = dir_x ? (spr_x >= X_MAX - dx) : (spr_x <= dx);
  wire       hit_y = dir_y ? (spr_y >= Y_MAX - dy) : (spr_y <= dy);
  wire [9:0] next_x = hit_x ? (dir_x ? X_MAX[9:0] : 10'd0) : (dir_x ? spr_x + dx : spr_x - dx);
  wire [9:0] next_y = hit_y ? (dir_y ? Y_MAX[9:0] : 10'd0) : (dir_y ? spr_y + dy : spr_y - dy);

  always @(posedge clk) begin
    if (reset) begin
      frame       <= 0;
      spr_x       <= 10'd100;
      spr_y       <= 10'd60;
      dir_x       <= 1'b1;
      dir_y       <= 1'b1;
      color_idx   <= 0;
      party       <= 0;
      paused      <= 0;
      bg_offset   <= 0;
      prev_b      <= 0;
      prev_select <= 0;
      prev_start  <= 0;
      snd_time    <= 0;
      snd_jingle  <= 0;
      snd_high    <= 0;
    end else if (frame_tick) begin
      // Buttons work even while paused
      prev_b      <= gp_b;
      prev_select <= gp_select;
      prev_start  <= gp_start;
      if (press_start)  paused <= ~paused;
      if (press_select) bg_offset <= bg_offset + 1;
      if (snd_time != 0) snd_time <= snd_time - 1;

      if (!pause) begin
        frame <= frame + 1;
        spr_x <= next_x;
        spr_y <= next_y;

        // Bounce off walls; otherwise the D-pad can choose the direction
        if (hit_x)         dir_x <= ~dir_x;
        else if (gp_left)  dir_x <= 1'b0;
        else if (gp_right) dir_x <= 1'b1;
        if (hit_y)         dir_y <= ~dir_y;
        else if (gp_up)    dir_y <= 1'b0;
        else if (gp_down)  dir_y <= 1'b1;

        if (hit_x || hit_y || press_b) color_idx <= color_idx + 1;

        if (hit_x && hit_y) begin
          party      <= 6'd63;   // corner! celebrate for ~1 second
          snd_time   <= 5'd31;
          snd_jingle <= 1'b1;
        end else begin
          if (party != 0) party <= party - 1;
          // Wall beep, unless it would cut the corner jingle short
          if ((hit_x || hit_y) && !(snd_jingle && snd_time != 0)) begin
            snd_time   <= 5'd6;
            snd_jingle <= 1'b0;
            snd_high   <= hit_y;
          end
        end
      end
    end
  end

  // ---------------------------------------------------------------------
  // Cat sprite: 16x16 pixels, 2 bits each
  //   0 = transparent, 1 = fur (palette color), 2 = white, 3 = black
  // ---------------------------------------------------------------------
  wire [10:0] rel_x = {1'b0, hpos} - {1'b0, spr_x};
  wire [10:0] rel_y = {1'b0, vpos} - {1'b0, spr_y};
  wire        in_box = (rel_x[10:6] == 0) && (rel_y[10:6] == 0);  // 0..63 on both axes
  wire [3:0]  col = rel_x[5:2];
  wire [3:0]  row = rel_y[5:2];

  reg [31:0] sprite_row;
  always @(*) begin
    case (row)
      4'd0 : sprite_row = 32'h14000014;  // .BB..........BB.
      4'd1 : sprite_row = 32'h15000054;  // .BBB........BBB.
      4'd2 : sprite_row = 32'h19400164;  // .BLBB......BBLB.
      4'd3 : sprite_row = 32'h19555564;  // .BLBBBBBBBBBBLB.
      4'd4 : sprite_row = 32'h15555554;  // .BBBBBBBBBBBBBB.
      4'd5 : sprite_row = 32'h16A55A94;  // .BBLLLBBBBLLLBB.
      4'd6 : sprite_row = 32'h16E55B94;  // .BBLKLBBBBLKLBB.
      4'd7 : sprite_row = 32'h16E55B94;  // .BBLKLBBBBLKLBB.
      4'd8 : sprite_row = 32'h15555554;  // .BBBBBBBBBBBBBB.
      4'd9 : sprite_row = 32'hA957D56A;  // LLLBBBBKKBBBBLLL
      4'd10: sprite_row = 32'h155BE554;  // .BBBBBLKKLBBBBB.
      4'd11: sprite_row = 32'hA96EB96A;  // LLLBBLKLLKLBBLLL
      4'd12: sprite_row = 32'h155AA554;  // .BBBBBLLLLBBBBB.
      4'd13: sprite_row = 32'h05555550;  // ..BBBBBBBBBBBB..
      4'd14: sprite_row = 32'h01555540;  // ...BBBBBBBBBB...
      4'd15: sprite_row = 32'h00555500;  // ....BBBBBBBB....
    endcase
  end

  // Column 0 is stored in the top two bits, so flip the column index
  wire [1:0] spr_pix = sprite_row[{~col, 1'b0} +: 2];

  // Bright fur colors the cat cycles through: {R,G,B}, 2 bits each
  reg [5:0] body_color;
  always @(*) begin
    case (color_idx)
      3'd0: body_color = 6'b11_10_00;  // orange (ginger cat)
      3'd1: body_color = 6'b11_11_00;  // yellow
      3'd2: body_color = 6'b00_11_00;  // green
      3'd3: body_color = 6'b00_11_11;  // cyan
      3'd4: body_color = 6'b01_01_11;  // blue
      3'd5: body_color = 6'b10_00_11;  // purple
      3'd6: body_color = 6'b11_01_10;  // pink
      3'd7: body_color = 6'b11_00_00;  // red
    endcase
  end

  // ---------------------------------------------------------------------
  // Backgrounds (kept dim-ish so the cat stands out)
  // ---------------------------------------------------------------------
  wire [9:0] sum   = hpos + vpos + {frame[8:0], 1'b0};
  wire [9:0] xored = (hpos ^ vpos) + frame;
  wire       check = hpos[5] ^ vpos[5] ^ frame[6];
  wire [9:0] bar_t = vpos + {frame[8:0], 1'b0};
  wire [4:0] bar   = bar_t[5] ? ~bar_t[4:0] : bar_t[4:0];  // triangle wave

  reg [5:0] bg_color;
  always @(*) begin
    case (bg_mode)
      2'd0: bg_color = {1'b0, sum[8], 1'b0, sum[7], 1'b0, sum[6]};        // rainbow stripes
      2'd1: bg_color = {xored[7:6], xored[6:5], xored[5:4]} & 6'b10_10_10 // xor munching
                     | {1'b0, xored[3], 4'b0};
      2'd2: bg_color = check ? 6'b00_01_10 : 6'b00_00_01;                  // scrolling checkers
      2'd3: bg_color = {bar[4:3], bar[4], 1'b0, 2'b00};                    // red/orange copper bars
    endcase
  end

  // ---------------------------------------------------------------------
  // Final pixel
  // ---------------------------------------------------------------------
  wire show_spr = in_box && (spr_pix != 2'd0);

  reg [5:0] pixel;
  always @(*) begin
    if (!display_on)
      pixel = 6'b0;  // must be black during blanking
    else if (show_spr)
      case (spr_pix)
        2'd1:    pixel = body_color;
        2'd2:    pixel = 6'b11_11_11;  // white
        default: pixel = 6'b00_00_00;  // black
      endcase
    else if (party != 0)
      pixel = ~bg_color ^ {6{frame[2]}};  // flashing party background
    else
      pixel = bg_color;
  end

  // Register the outputs so every pin changes cleanly on the clock edge.
  // hsync/vsync are already registered inside hvsync_generator, so the
  // color and sync signals stay lined up.
  reg [5:0] rgb;
  always @(posedge clk) begin
    if (reset) rgb <= 0;
    else rgb <= pixel;
  end

  wire [1:0] R = rgb[5:4];
  wire [1:0] G = rgb[3:2];
  wire [1:0] B = rgb[1:0];

  // Tiny VGA PMOD pinout. 640x480 uses negative sync pulses, hence the ~.
  assign uo_out = {~hsync, B[0], G[0], R[0], ~vsync, B[1], G[1], R[1]};

  // ---------------------------------------------------------------------
  // Sound: a square wave on uio[7] for the Audio PMOD.
  // A counter counts clock cycles and flips the output every `half` cycles,
  // so the pitch is 25.175 MHz / (2 * half).
  // ---------------------------------------------------------------------
  wire [1:0] note = ~snd_time[4:3];  // jingle: 4 notes, 8 frames each

  reg [14:0] half;
  always @(*) begin
    if (snd_jingle)
      case (note)
        2'd0: half = 15'd12022;  // C6
        2'd1: half = 15'd9543;   // E6
        2'd2: half = 15'd8028;   // G6
        2'd3: half = 15'd6011;   // C7
      endcase
    else
      half = snd_high ? 15'd10713 : 15'd14304;  // D6 / A5
  end

  reg [14:0] tone_cnt;
  reg        audio;
  always @(posedge clk) begin
    if (reset || snd_time == 0 || mute) begin
      tone_cnt <= 0;
      audio    <= 0;
    end else if (tone_cnt >= half) begin
      tone_cnt <= 0;
      audio    <= ~audio;
    end else begin
      tone_cnt <= tone_cnt + 1;
    end
  end

  assign uio_out = {audio, 7'b0};
  assign uio_oe  = 8'b1000_0000;  // only uio[7] is an output

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, uio_in, gp_y, gp_x, gp_l, gp_r, gp_present, 1'b0};

endmodule
