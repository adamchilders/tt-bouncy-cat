/*
 * Fast "virtual monitor" testbench: runs the design for a few frames and
 * writes every visible pixel to a binary file (one byte per pixel = the raw
 * uo_out value), plus the audio pin sampled at ~22 kHz to a second file.
 * render.py turns those into PNG / GIF / WAV files.
 *
 * Run it with:  make -C test render
 * Options (plusargs):
 *   +out=<file>   pixel output file (audio goes to <file>.audio)
 *   +corner       start the cat 10 frames away from a corner (use with turbo)
 */

`default_nettype none
`timescale 1ns / 1ps

module vga_render_tb;

  parameter FRAMES = 4;
  parameter [7:0] UI = 8'h00;

  reg clk = 0;
  reg rst_n = 0;
  wire [7:0] uo_out, uio_out, uio_oe;

  tt_um_adamchilders_bouncy_cat dut (
      .ui_in(UI), .uo_out(uo_out), .uio_in(8'h00), .uio_out(uio_out),
      .uio_oe(uio_oe), .ena(1'b1), .clk(clk), .rst_n(rst_n)
  );

  always #20 clk = ~clk;  // ~25 MHz

  integer fd, fa, f, line, px, n;
  reg [8*64-1:0] out_name;
  reg [8*64-1:0] audio_name;

  // Sample the audio pin every 1144 clocks (~22 kHz)
  initial begin
    @(posedge rst_n);
    forever begin
      repeat (1144) @(posedge clk);
      $fwrite(fa, "%c", uio_out[7] ? 8'd200 : 8'd56);
    end
  end

  initial begin
    if (!$value$plusargs("out=%s", out_name)) out_name = "frames.bin";
    $sformat(audio_name, "%0s.audio", out_name);
    fd = $fopen(out_name, "wb");
    fa = $fopen(audio_name, "wb");
    repeat (4) @(posedge clk);
    rst_n = 1;
    if ($test$plusargs("corner")) begin
      // With turbo (5 px/frame across, 3 px/frame down) this reaches the
      // bottom-right corner in exactly 10 frames
      @(posedge clk);
      dut.spr_x = 10'd521;
      dut.spr_y = 10'd383;
    end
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
