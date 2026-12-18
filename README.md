# Dance Dance Revolution on a CRISC16 CPU

A four-lane rhythm game running on a custom 16-bit CRISC16 processor, implemented on the DE1 SoC . Players hit D, F, J and K in time with scrolling arrows shown on a VGA monitor.

Final project for ECE/CS 3710 Computer Design Lab, University of Utah, Fall 2026, Team 7.

**Team:** Raymond Tran, Robert Bulanon, Anna Larson, Dhiab Vaheedudheen

## What it does

- Runs a game written in CRISC16 assembly on a CPU built over the course labs.
- Reads a PS/2 keyboard (D, F, J, K as left, down, up, right). The four board buttons KEY0 to KEY3 are a second input path.
- Draws the game on a VGA monitor with a 40 x 30 tile display.
- Mixes a short sound effect with line-in audio through the on-board WM8731 codec, and starts the round when the music gets loud enough.
- Supports taps and held notes, with four chart levels chosen by two switches.

## Key design idea

The central problem was deciding when a player pressed a key. A busy processor may reach its input routine long after the press, so the hardware records the frame count when a lane is first pressed and holds it until software clears the event. The program judges that stored time, so scoring does not depend on how late the CPU reads the key. The game rules stay in software, so penalties and timing windows can change without touching the hardware.

## System overview

| Block | Role |
|---|---|
| `CRISC16 CPU` | PC, IR, ALU, 16 x 16-bit register file, controller FSM. Unchanged from Lab 4. |
| `ddr_top` + `mmio_bus` | Address decode and a registered read path, so devices match block RAM latency |
| `u_ram` | 8,192 x 16 program and data RAM, loaded from `ddr_game.hex` |
| `u_kb` | PS/2 receiver (`ps2_rx`), key decoder, and per-lane event registers with timestamps |
| `frame_timer` | Turns vertical sync into a frame counter used as the shared time base |
| `vga_controller`, `tiles`, `glyph_bitgen` | 640 x 480 at 60 Hz, dual-clock tile RAM and glyph ROM renderer |
| `u_audio` | WM8731 configuration over I2C, I2S audio path, effect ROM, music detector |

## Controls and board settings

| Input | Function |
|---|---|
| D, F, J, K | Left, down, up, right lanes |
| KEY0 to KEY3 | Same four lanes |
| SW9 | Reset: lower to clear, raise to release |
| SW1 | Skips music detection, for silent testing |
| Two level switches | Select one of four charts |
| SW0 | Shows frame count or program counter on HEX5 to HEX2 |

HEX1 and HEX0 show the last keyboard byte. LEDR[3:0] show held lanes and LEDR[9] follows the internal reset.

## Game rules

- A hit needs a press in the right lane within 9 frames of the note.
- Score starts at 100. Each hit is +10, a press with no matching note is -10, and a missed note is -20.
- Finishing a hold earns another +10. Releasing up to six frames early still counts.
- The score is also your life: the round fails if it falls below one.

## Memory map (word addresses)

| Range | Contents |
|---|---|
| `0000-1FFF` | RAM (program, data, four 1,024-word chart banks at `1000-1FFF`) |
| `8000-87FF` | Tile RAM (write only) |
| `F000` | Frame counter (any write clears it) |
| `F002-F004` | Held lanes, pending and lost presses, write-ones-to-clear |
| `F005-F008` | Press timestamps for lanes 0 to 3 |
| `F009` | Last valid PS/2 byte |
| `F00A` | Audio control |
| `F00B-F00C` | Music started and SW1, level bits |
| `F0F0-F0F1` | Score and debug |

## Repository layout

Adjust to match your folders.

```
ALU/       Contains the RTL files and testbenches used for the ALU (Lab 1)
Demo Files/    Contains the zip file used for the final (demo) implementation, as well as the game logic in python. All RTL files, as well as the .qsf and .sdc file, are included in the zip file. 
Lab3/     Contains the RTL and testbenches for the Memory Interface (Lab 3)
Lab4/       Holds the CPU top file, additional RTL files, the hex and asm files for lab checkoff, and testbenches.
PS2 keyboard files/      Holds the RTL and testbench files for the PS/2 keyboard
VGA/            Holds the RTL and testbench files for the VGA monitor
assembler/      Holds the assembler and the ddr_game files in assembly and hex
lab2/           Holds the RTL and testbench files for the ALU datapath and regfile (Lab 2)
```

## Building and running

**Hardware**
1. Open the Quartus Prime Lite 25.1 project with revision `ddr_top`.
2. Keep the `.hex` initialization files in the project folder.
3. Make sure `ddr_top_pins.qsf` is applied and `ddr_top.sdc` is added to the project.
4. Compile and program the DE1-SoC over JTAG.
5. Connect a PS/2 keyboard, a VGA monitor and the audio line in and out. Raise SW9 to start.

**Software**
- `assembler.py` is a two-pass assembler that turns CRISC16 assembly into the `.hex` memory image. It has a `--check` option for comparing output against a reference file.
- `ddr_game.py` is the Python prototype of the scoring rules.

## Verification

- Verilator ran the unmodified `ddr_top` through two scenarios: a correctly timed tap, a missed note, and a held note with a release at the window edge.
- The self-checking testbench for the PS/2 receiver caught a parity calculation bug during development.
- The assembler reproduced all 61 words of the Lab 4 reference and all 784 game program words.
- Yosys reported no structural errors.

## Synthesis results

| Resource | Used |
|---|---|
| ALMs | 965 of 32,070 (3%) |
| M10K blocks | 27 of 397 (7%) |
| I/O pins | 101 of 457 (22%) |
| DSP blocks, PLLs | 0 |

## Known limitations

- Song audio comes from a laptop through line in. Storing the song in on-chip memory was not finished.
- The start prompt stays on screen during play.
- Rapid repeated presses on one lane before software reads them set a lost flag instead of queuing.
- Timing at 50 MHz and 25 MHz was not verified in the archived Quartus reports.
- Simulation results do not cover analog audio or real board timing.

## Tools used

Quartus Prime Lite 25.1, Verilator 5.054, Yosys 0.71, Python 3.
