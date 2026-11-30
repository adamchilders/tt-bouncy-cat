/*
 * Bouncy Cat: a VGA game for Tiny Tapeout.
 *
 * Catch the fish, dodge the yarn! Steer the cat with a gamepad to catch
 * each fish before the timer bar runs out. Every fish adds to your score,
 * and the yarn gets faster as you go. Touch the yarn or run out of time
 * and it's game over.
 *
 * With no game running, the cat bounces around the screen on its own.
 *
 * Video goes to a Tiny VGA PMOD (2 bits per color = 64 colors) on uo_out.
 * Sound goes to a Tiny Tapeout Audio PMOD on uio[7].
 * A SNES-style controller connects through the Gamepad PMOD on ui_in[6:4].
 *
 * Switches (ui_in):
 *   [0]   pause
 *   [6:4] Gamepad PMOD (data, clock, latch)
 *   [7]   mute
 *
 * Gamepad:
 *   START  start a game / pause
 *   D-pad  move the cat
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
  // Gamepad. The PMOD sends 12 buttons in this order:
  //   B Y SELECT START UP DOWN LEFT RIGHT A X L R
  // We only keep the 5 the game uses, which saves chip area. With no
  // controller plugged in every bit reads 1; a real D-pad can't press LEFT
  // and RIGHT together, so that's how we spot "no controller".
  // ---------------------------------------------------------------------
  wire [11:0] pad_bits;

  gamepad_pmod_driver #(.BIT_WIDTH(12)) gamepad (
      .rst_n     (rst_n),
      .clk       (clk),
      .pmod_data (ui_in[6]),
      .pmod_clk  (ui_in[5]),
      .pmod_latch(ui_in[4]),
      .data_reg  (pad_bits)
  );

  wire gp_present = !(pad_bits[5] && pad_bits[4]);
  wire gp_start = gp_present && pad_bits[8];
  wire gp_up    = gp_present && pad_bits[7];
  wire gp_down  = gp_present && pad_bits[6];
  wire gp_left  = gp_present && pad_bits[5];
  wire gp_right = gp_present && pad_bits[4];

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
  // Game state
  // ---------------------------------------------------------------------
  localparam TITLE = 2'd0;  // cat bounces around by itself
  localparam PLAY  = 2'd1;
  localparam OVER  = 2'd2;  // game over: everything freezes, score stays up

  reg [1:0] state;
  reg [6:0] frame;        // frame counter, drives the animations
  reg       paused;       // toggled by START while playing
  reg       prev_start;   // START button last frame, to spot new presses
  reg [4:0] score;        // fish caught
  reg [5:0] timer;        // time left to catch this fish (the bar on top)
  reg [5:0] fish_gx;      // fish position on a 16x16 pixel grid
  reg [4:0] fish_gy;
  reg [2:0] color_idx;    // cat fur color
  reg       got_fish;     // set while drawing if the cat touched the fish
  reg       got_yarn;     // ...or the yarn

  // Sound (see the sound section below)
  localparam SND_YAY = 1'b0, SND_SAD = 1'b1;
  reg [4:0] snd_time;     // frames left to play
  reg       snd_kind;

  wire playing  = (state == PLAY);
  wire pause    = ui_in[0] ^ paused;
  wire move     = frame_tick && !pause && (state != OVER);
  wire press_start = gp_start & ~prev_start;

  // Difficulty goes up every 4 fish, up to level 3
  wire [1:0] level = (score >= 5'd12) ? 2'd3 : score[3:2];

  // ---------------------------------------------------------------------
  // Things that move: the cat and a ball of yarn
  // ---------------------------------------------------------------------
  wire       start_game = frame_tick && press_start && (state != PLAY);

  // Positions are in 4-pixel units (see mover.v)
  wire [7:0] cat_x, yarn_x;
  wire [6:0] cat_y, yarn_y;

  // On the title screen the cat drifts: 4 px across every other frame and
  // 4 px down every fourth frame. While playing it moves 4 px per frame.
  mover #(.X_MAX(8'd144), .Y_MAX(7'd104), .X0(8'd72), .Y0(7'd52)) cat (
      .clk(clk), .reset(reset), .load(start_game),
      .step_x(move && (playing || frame[0])),
      .step_y(move && (playing || frame[1:0] == 2'b00)),
      .auto(!playing),
      .left(gp_left), .right(gp_right), .up(gp_up), .down(gp_down),
      .x(cat_x), .y(cat_y)
  );

  // Yarn speed: moves 4 pixels on 1/2, 3/4 or all frames depending on level
  wire yarn_go = move && playing &&
                 (level[1] || (level[0] ? (frame[1:0] != 2'b00) : frame[0]));

  mover #(.X_MAX(8'd156), .Y_MAX(7'd116), .X0(8'd4), .Y0(7'd10)) yarn_move (
      .clk(clk), .reset(reset), .load(start_game),
      .step_x(yarn_go), .step_y(yarn_go && (frame[1:0] != 2'b11)),  // a not-quite-diagonal angle
      .auto(1'b1), .left(1'b0), .right(1'b0), .up(1'b0), .down(1'b0),
      .x(yarn_x), .y(yarn_y)
  );

  // Where the next fish appears: mix together things that are always
  // changing (yarn position, cat position, frame count). A dedicated
  // random number generator would cost too much chip area.
  wire [5:0] rand_gx = {1'b0, yarn_x[4:0] ^ frame[4:0]} + 6'd3;                       // 3..34
  wire [4:0] rand_gy = {1'b0, yarn_y[3:0] ^ cat_x[4:1]} + {2'b0, frame[2:0]} + 5'd2;  // 2..24

  // ---------------------------------------------------------------------
  // Once-per-frame game logic
  // ---------------------------------------------------------------------
  always @(posedge clk) begin
    if (reset) begin
      state      <= TITLE;
      frame      <= 0;
      paused     <= 0;
      prev_start <= 0;
      score      <= 0;
      timer      <= 0;
      fish_gx    <= 0;
      fish_gy    <= 0;
      color_idx  <= 0;
      snd_time   <= 0;
      snd_kind   <= SND_YAY;
    end else if (frame_tick) begin
      prev_start <= gp_start;
      if (!pause) frame <= frame + 1;
      if (snd_time != 0) snd_time <= snd_time - 1;

      case (state)
        TITLE, OVER: begin
          if (press_start) begin
            state     <= PLAY;
            paused    <= 0;
            score     <= 0;
            timer     <= 6'd63;
            fish_gx   <= rand_gx;
            fish_gy   <= rand_gy;
            color_idx <= 0;
          end
        end

        PLAY: begin
          if (press_start) paused <= ~paused;
          if (!pause) begin
            if (got_yarn || timer == 0) begin
              state    <= OVER;
              snd_time <= 5'd31;
              snd_kind <= SND_SAD;
            end else if (got_fish) begin
              if (score != 5'd31) score <= score + 1;
              timer     <= 6'd63;
              fish_gx   <= rand_gx;
              fish_gy   <= rand_gy;
              color_idx <= color_idx + 1;
              snd_time  <= 5'd31;
              snd_kind  <= SND_YAY;
            end else if (frame[2:0] == 3'd0) begin
              timer <= timer - 1;  // every 8 frames: runs out after ~8.5 seconds
            end
          end
        end

        default: state <= TITLE;
      endcase
    end
  end

  // ---------------------------------------------------------------------
  // Sprites
  // ---------------------------------------------------------------------

  // Cat: 16x16 pixels, 2 bits each, drawn 4x bigger (64x64)
  //   0 = transparent, 1 = fur (palette color), 2 = white, 3 = black
  wire [7:0] cat_rx = hpos[9:2] - cat_x;            // in 4-pixel units,
  wire [7:0] cat_ry = vpos[9:2] - {1'b0, cat_y};     // which is exactly one cat pixel
  wire       cat_box = (cat_rx[7:4] == 0) && (cat_ry[7:4] == 0);
  wire [3:0] cat_col = cat_rx[3:0];
  wire [3:0] cat_row = cat_ry[3:0];

  // The cat is the same on both sides, so only the left half is stored and
  // the right half is drawn as its mirror image. That halves this table.
  reg [15:0] cat_half;
  always @(*) begin
    case (cat_row)
      4'd0 : cat_half = 16'h1400;  // .BB.....
      4'd1 : cat_half = 16'h1500;  // .BBB....
      4'd2 : cat_half = 16'h1940;  // .BLBB...
      4'd3 : cat_half = 16'h1955;  // .BLBBBBB
      4'd4 : cat_half = 16'h1555;  // .BBBBBBB
      4'd5 : cat_half = 16'h16A5;  // .BBLLLBB
      4'd6 : cat_half = 16'h16E5;  // .BBLKLBB
      4'd7 : cat_half = 16'h16E5;  // .BBLKLBB
      4'd8 : cat_half = 16'h1555;  // .BBBBBBB
      4'd9 : cat_half = 16'hA957;  // LLLBBBBK
      4'd10: cat_half = 16'h155B;  // .BBBBBLK
      4'd11: cat_half = 16'hA96E;  // LLLBBLKL
      4'd12: cat_half = 16'h155A;  // .BBBBBLL
      4'd13: cat_half = 16'h0555;  // ..BBBBBB
      4'd14: cat_half = 16'h0155;  // ...BBBBB
      4'd15: cat_half = 16'h0055;  // ....BBBB
    endcase
  end
  wire [2:0] half_col = cat_col[3] ? ~cat_col[2:0] : cat_col[2:0];  // 8..15 -> 7..0
  // Column 0 is stored in the top two bits, so flip the column index
  wire [1:0] cat_pix = cat_box ? cat_half[{~half_col, 1'b0} +: 2] : 2'd0;

  // Fish: 8x8 pixels, 1 bit each, drawn 2x bigger (16x16).
  // It sits on a 16-pixel grid, so finding it needs no subtraction at all.
  wire fish_box = (hpos[9:4] == fish_gx) && (vpos[9:4] == {1'b0, fish_gy});
  reg [7:0] fish_bits;
  always @(*) begin
    case (vpos[3:1])
      3'd0: fish_bits = 8'b00000000;
      3'd1: fish_bits = 8'b00011000;
      3'd2: fish_bits = 8'b01111101;
      3'd3: fish_bits = 8'b11011111;  // the 0 is its eye
      3'd4: fish_bits = 8'b11111111;
      3'd5: fish_bits = 8'b01111101;
      3'd6: fish_bits = 8'b00011000;
      3'd7: fish_bits = 8'b00000000;
    endcase
  end
  wire fish_pix = playing && fish_box && fish_bits[~hpos[3:1]];

  // Yarn pixels come from the yarn module
  wire yarn_pix_raw;
  yarn yarn_draw (.hpos(hpos), .vpos(vpos), .x(yarn_x), .y(yarn_y), .pixel(yarn_pix_raw));
  wire yarn_pix = (state != TITLE) && yarn_pix_raw;

  // ---------------------------------------------------------------------
  // Collisions, checked pixel by pixel while the picture is drawn: if the
  // cat and a fish (or yarn) light up the same pixel, they're touching.
  // ---------------------------------------------------------------------
  wire cat_solid = (cat_pix != 2'd0);
  always @(posedge clk) begin
    if (reset || frame_tick) begin
      got_fish <= 0;
      got_yarn <= 0;
    end else if (display_on && cat_solid) begin
      if (fish_pix) got_fish <= 1;
      if (yarn_pix) got_yarn <= 1;
    end
  end

  // ---------------------------------------------------------------------
  // Score and timer display along the top of the screen
  //   score: one yellow block per fish   timer: a shrinking bar
  // ---------------------------------------------------------------------
  wire show_hud   = (state != TITLE);
  wire score_pix  = show_hud && (vpos[9:3] == 7'd1) && (hpos[9:4] != 0) &&
                    (hpos[9:4] <= {1'b0, score}) && (hpos[3:2] != 2'b11);
  wire timer_pix  = show_hud && (vpos[9:2] == 8'd5) && (hpos[9:3] < {1'b0, timer});  // 8 px per tick
  wire timer_low  = (timer[5:4] == 2'b00);

  // ---------------------------------------------------------------------
  // Colors
  // ---------------------------------------------------------------------
  reg [5:0] fur;
  always @(*) begin
    case (color_idx)
      3'd0: fur = 6'b11_10_00;  // orange (ginger cat)
      3'd1: fur = 6'b11_11_00;  // yellow
      3'd2: fur = 6'b00_11_00;  // green
      3'd3: fur = 6'b00_11_11;  // cyan
      3'd4: fur = 6'b01_01_11;  // blue
      3'd5: fur = 6'b10_00_11;  // purple
      3'd6: fur = 6'b11_01_10;  // pink
      3'd7: fur = 6'b11_00_00;  // red
    endcase
  end

  // Background: slowly scrolling dark blue checkers, so the game pieces stand out
  wire       squares = hpos[5] ^ vpos[5] ^ frame[6];
  wire [5:0] bg = squares ? 6'b00_01_10 : 6'b00_00_01;

  reg [5:0] pixel;
  always @(*) begin
    if (!display_on)
      pixel = 6'b0;  // must be black during blanking
    else if (cat_solid)
      case (cat_pix)
        2'd1:    pixel = fur;
        2'd2:    pixel = 6'b11_11_11;  // white
        default: pixel = 6'b00_00_00;  // black
      endcase
    else if (fish_pix)
      pixel = 6'b01_11_11;             // light blue fish
    else if (yarn_pix)
      pixel = 6'b11_00_11;             // magenta yarn
    else if (score_pix)
      pixel = 6'b11_11_00;             // yellow score blocks
    else if (timer_pix)
      pixel = timer_low ? 6'b11_00_00 : 6'b00_11_00;  // green, red when low
    else if (state == OVER && snd_time != 0 && frame[2])
      pixel = 6'b11_00_00;             // game over flash, while the sad tune plays
    else if (state == OVER)
      pixel = {bg[3:2], 4'b0};         // dim red background
    else
      pixel = bg;
  end

  // The colors go straight to the pins. (hsync/vsync come out of a register
  // in hvsync_generator, so the picture sits 1 pixel left of perfect, which
  // no monitor will notice. Skipping a color register saves chip area.)
  wire [1:0] R = pixel[5:4];
  wire [1:0] G = pixel[3:2];
  wire [1:0] B = pixel[1:0];

  // Tiny VGA PMOD pinout. 640x480 uses negative sync pulses, hence the ~.
  assign uo_out = {~hsync, B[0], G[0], R[0], ~vsync, B[1], G[1], R[1]};

  // ---------------------------------------------------------------------
  // Sound: a square wave on uio[7] for the Audio PMOD.
  // A counter counts screen lines (31,469 per second) and flips the output
  // every `half + 1` lines, so the pitch is 31469 / (2 * (half + 1)) Hz.
  // ---------------------------------------------------------------------
  wire [1:0] note = ~snd_time[4:3];  // tunes have 4 notes, 8 frames each

  reg [5:0] half;
  always @(*) begin
    case (snd_kind)
      SND_YAY:  // caught a fish: rising C6 E6 G6 C7 (roughly)
        case (note)
          2'd0: half = 6'd14;
          2'd1: half = 6'd11;
          2'd2: half = 6'd9; 
          2'd3: half = 6'd7;
        endcase
      default:  // game over: falling G5 E5 C5 G4
        case (note)
          2'd0: half = 6'd19;
          2'd1: half = 6'd23;
          2'd2: half = 6'd29;
          2'd3: half = 6'd39;
        endcase
    endcase
  end

  reg [5:0] tone_cnt;
  reg       audio;
  wire      line_end = (hpos == 10'd799);
  always @(posedge clk) begin
    if (reset || snd_time == 0 || ui_in[7]) begin  // ui[7] = mute
      tone_cnt <= 0;
      audio    <= 0;
    end else if (line_end) begin
      if (tone_cnt >= half) begin
        tone_cnt <= 0;
        audio    <= ~audio;
      end else begin
        tone_cnt <= tone_cnt + 1;
      end
    end
  end

  assign uio_out = {audio, 7'b0};
  assign uio_oe  = 8'b1000_0000;  // only uio[7] is an output

  // List all unused inputs to prevent warnings
  wire _unused = &{ena, ui_in[3:1], uio_in, pad_bits[11:9], pad_bits[3:0], 1'b0};

endmodule
