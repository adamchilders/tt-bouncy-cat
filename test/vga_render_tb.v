/*
 * Fast "virtual monitor" testbench: runs the design for a few frames and
 * writes every visible pixel to a binary file (one byte per pixel = the raw
 * uo_out value), plus the audio pin sampled at ~22 kHz to a second file.
 * render.py turns those into PNG / GIF / WAV files.
 *
 * Run it with:  make -C test render
 * Options (plusargs):
 *   +out=<file>   pixel output file (audio goes to <file>.audio)
 *   +play         a robot player presses START and chases the fish
 */

`default_nettype none
`timescale 1ns / 1ps

module vga_render_tb;

  parameter FRAMES = 4;
  parameter [7:0] UI = 8'h00;

  reg clk = 0;
  reg rst_n = 0;
  reg [2:0] pad = 3'b000;  // gamepad PMOD pins: {data, clock, latch}
  wire [7:0] uo_out, uio_out, uio_oe;

  tt_um_adamchilders_bouncy_cat dut (
      .ui_in(UI | {1'b0, pad, 4'b0}), .uo_out(uo_out), .uio_in(8'h00),
      .uio_out(uio_out), .uio_oe(uio_oe), .ena(1'b1), .clk(clk), .rst_n(rst_n)
  );

  always #20 clk = ~clk;  // ~25 MHz

  // ---------------------------------------------------------------------
  // Pretend to be the Gamepad PMOD: shift out 12 buttons, then latch.
  // Order: B Y SELECT START UP DOWN LEFT RIGHT A X L R
  // ---------------------------------------------------------------------
  task send_buttons(input [11:0] buttons);
    integer i;
    begin
      for (i = 11; i >= 0; i = i - 1) begin
        pad = {buttons[i], 2'b00};
        repeat (4) @(posedge clk);
        pad = {buttons[i], 2'b10};
        repeat (4) @(posedge clk);
      end
      pad = 3'b001;
      repeat (4) @(posedge clk);
      pad = 3'b000;
    end
  endtask

  localparam [11:0] START = 12'b0001_0000_0000;
  localparam [11:0] UP    = 12'b0000_1000_0000;
  localparam [11:0] DOWN  = 12'b0000_0100_0000;
  localparam [11:0] LEFT  = 12'b0000_0010_0000;
  localparam [11:0] RIGHT = 12'b0000_0001_0000;

  // The robot player: once per frame, steer the cat's middle toward the fish
  integer fx, fy, cx, cy, n;
  reg [11:0] want;
  initial begin
    if ($test$plusargs("play")) begin
      @(posedge rst_n);
      @(negedge uo_out[3]);
      send_buttons(START);
      @(negedge uo_out[3]);
      send_buttons(0);
      forever begin
        @(negedge uo_out[3]);
        fx = dut.fish_gx * 16 + 8;
        fy = dut.fish_gy * 16 + 8;
        cx = dut.cat.x * 4 + 32;
        cy = dut.cat.y * 4 + 32;
        want = 0;
        if (fx < cx - 2) want = want | LEFT;
        if (fx > cx + 2) want = want | RIGHT;
        if (fy < cy - 2) want = want | UP;
        if (fy > cy + 2) want = want | DOWN;
        send_buttons(want);
      end
    end
  end

  // Sample the audio pin every 1144 clocks (~22 kHz)
  integer fd, fa, f, line, px;
  initial begin
    @(posedge rst_n);
    forever begin
      repeat (1144) @(posedge clk);
      $fwrite(fa, "%c", uio_out[7] ? 8'd200 : 8'd56);
    end
  end

  reg [8*64-1:0] out_name;
  reg [8*64-1:0] audio_name;

  initial begin
    if (!$value$plusargs("out=%s", out_name)) out_name = "frames.bin";
    $sformat(audio_name, "%0s.audio", out_name);
    fd = $fopen(out_name, "wb");
    fa = $fopen(audio_name, "wb");
    repeat (4) @(posedge clk);
    rst_n = 1;
    for (f = 0; f < FRAMES; f = f + 1) begin
      // Wait for the end of a VSYNC pulse (pin goes back high)...
      @(posedge uo_out[3]);
      // ...then skip the vertical back porch (33 lines; the last one is
      // skipped by the first HSYNC wait in the loop below)
      for (line = 0; line < 32; line = line + 1) @(posedge uo_out[7]);
      for (line = 0; line < 480; line = line + 1) begin
        // End of HSYNC, then 48 clocks of horizontal back porch
        @(posedge uo_out[7]);
        repeat (48) @(posedge clk);
        for (px = 0; px < 640; px = px + 1) begin
          @(negedge clk);
          $fwrite(fd, "%c", uo_out);
        end
      end
    end
    $fclose(fd);
    $fclose(fa);
    $finish;
  end

endmodule
