<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

Bouncy Cat draws a 640x480 @ 60 Hz VGA picture of a pixel-art cat bouncing
around the screen over an animated background. It beeps when it hits a wall,
and you can steer it with a SNES-style gamepad.

![The cat](cat.png)

- `hvsync_generator.v` counts pixels (0-799) and lines (0-524) and makes the
  HSYNC and VSYNC pulses that tell the monitor when to start a new line or a
  new frame.
- Once per frame, after the last visible line, the cat moves. When it hits
  an edge it reverses direction, changes to the next of 8 fur colors and
  beeps (A5 for the side walls, D6 for the top and bottom). If it hits a corner
  exactly, the background flashes and a four-note jingle plays.
- The cat is a 16x16 pixel-art sprite stored in a small ROM, with 2 bits per
  pixel (transparent, fur, white, black) and drawn 4x larger.
- For every pixel, the design shows the cat if it covers that pixel and the
  background pattern otherwise. All patterns are calculated on the fly from
  the pixel position and a frame counter, so the design needs no memory.
- Sound is a square wave: a counter flips the audio pin every N clock cycles,
  and N sets the pitch.
- `gamepad_pmod.v` (by Pat Deegan, Apache-2.0) reads the controller buttons
  from the Gamepad PMOD.

![The four backgrounds](backgrounds.png)

## How to test

Connect a Tiny VGA PMOD to the output pins and a VGA monitor, set the clock to
25.175 MHz (25 MHz also works on most monitors) and release reset.

| Input     | Function                                                  |
|-----------|-----------------------------------------------------------|
| `ui[0]`   | Pause                                                     |
| `ui[2:1]` | Background: 0 rainbow, 1 xor, 2 checkers, 3 copper bars   |
| `ui[3]`   | Turbo: faster bouncing                                    |
| `ui[6:4]` | Gamepad PMOD (leave these low if there's no gamepad)      |
| `ui[7]`   | Mute                                                      |

With a gamepad plugged in:

| Button | Function                              |
|--------|---------------------------------------|
| D-pad  | Steer: choose which way the cat heads |
| A      | Turbo while held                      |
| B      | Change fur color                      |
| SELECT | Next background                       |
| START  | Pause / unpause                       |

## External hardware

- [Tiny VGA PMOD](https://github.com/mole99/tiny-vga) on the output pins, and a VGA monitor
- [Audio PMOD](https://github.com/MichaelBell/tt-audio-pmod) on the bidirectional pins (optional)
- [Gamepad PMOD](https://github.com/psychogenic/gamepad-pmod) on the input pins, with a SNES-style controller (optional)
