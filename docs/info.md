<!---

This file is used to generate your project datasheet. Please fill in the information below and delete any unused
sections.

You can also include images in this folder and reference them in the markdown. Each image must be less than
512 kb in size, and the combined size of all images must be less than 1 MB.
-->

## How it works

Bouncy Cat is a little VGA game. Steer the cat with a gamepad to catch the
fish before the timer bar runs out, and don't touch the ball of yarn!

![Bouncy Cat being played](game.png)

- Each fish you catch adds a yellow block to your score, refills the timer,
  plays a happy tune and changes the cat's color.
- Every 4 fish, the yarn gets faster.
- Touch the yarn or let the timer run out and it's game over: the screen
  flashes red and a sad tune plays. Press START to play again.
- With no game running (the title screen), the cat drifts around by itself.

Inside the chip:

- `hvsync_generator.v` counts pixels (0-799) and lines (0-524) and makes the
  HSYNC and VSYNC pulses that tell the monitor when to start a new line or a
  new frame. 640x480 at 60 frames per second.
- `mover.v` moves things in 4-pixel steps, once per frame. It's used twice:
  for the cat and for the yarn.
- The cat is a 16x16 pixel-art sprite with 2 bits per pixel (transparent,
  fur, white, black), drawn 4x bigger. Because the cat is symmetrical, only
  the left half is stored and the right half is drawn mirrored.
- The fish and the yarn are 8x8 one-color sprites drawn 2x bigger. The fish
  sits on a 16-pixel grid, so finding it on screen is just a comparison.
- Collisions are checked pixel by pixel while the picture is drawn: if the
  cat and the fish (or yarn) would light up the same pixel, they're touching.
  This is how many classic consoles did it.
- Sound is a square wave: a counter flips the audio pin every N screen
  lines, and N sets the pitch.
- `gamepad_pmod.v` (by Pat Deegan, Apache-2.0) reads the controller.

## How to test

Connect a Tiny VGA PMOD to the output pins and a VGA monitor, and a Gamepad
PMOD with a SNES-style controller to the input pins. Set the clock to
25.175 MHz (25 MHz also works on most monitors) and release reset.

| Button | Function                   |
|--------|----------------------------|
| START  | Start a game / pause       |
| D-pad  | Move the cat               |

| Input     | Function                                              |
|-----------|-------------------------------------------------------|
| `ui[0]`   | Pause                                                 |
| `ui[6:4]` | Gamepad PMOD (leave these low if there's no gamepad)  |
| `ui[7]`   | Mute                                                  |

Without a gamepad you can still see the title screen, with the cat drifting
around.

## External hardware

- [Tiny VGA PMOD](https://github.com/mole99/tiny-vga) on the output pins, and a VGA monitor
- [Gamepad PMOD](https://github.com/psychogenic/gamepad-pmod) on the input pins, with a SNES-style controller
- [Audio PMOD](https://github.com/MichaelBell/tt-audio-pmod) on the bidirectional pins (optional)
