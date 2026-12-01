# Christmas Tree Bonus: Code Changes

The bonus in `Final_Project_Christmas_Tree.asm` adds a six-LED Christmas tree that shows progress through the final project. Each LED turns on at a specific program milestone and remains illuminated. The yellow top LED turns on when the final task finishes.

The LEDs form three rows: red-green-red at the bottom, two green LEDs in the middle, and one yellow LED at the top. One external SN74HC595 controls the tree.

## LED milestones

| LED | Color and position | Output / physical pin | When it turns on | `TREE` value afterward |
| --- | --- | --- | --- | --- |
| D1 | Red, bottom left | QA / 15 | Startup, before the original peripheral initialization and password display | `$01` |
| D2 | Green, bottom center | QB / 1 | The correct password is accepted, before displaying `CORRECT` | `$03` |
| D3 | Red, bottom right | QC / 2 | First entry into Task 1, after the `CORRECT` display delay | `$07` |
| D4 | Green, middle left | QD / 3 | First entry into Tasks 2 and 3 | `$0F` |
| D5 | Green, middle right | QE / 4 | Entry into Task 4, before the ending message scrolls | `$1F` |
| D6 | Yellow, top | QF / 5 | Task 4 finishes, after the LCD is switched off and before `FOREVER` | `$3F` |

Tasks 2 and 3 run together in the existing `DO_TASK23` section, so they share one progress milestone. PB1 still requests Task 4 through the existing IRQ and `STOPFLAG` mechanism.

## Changes to the code

### 1. One new RAM variable

```asm
TREE        DS.B  1       ; $01,$03,$07,$0F,$1F,$3F
```

`TREE` stores the complete output pattern. Bits 0-5 control D1-D6. The upper two bits remain zero, keeping unused outputs QG and QH LOW.

### 2. Tree initialization at startup

A short block was inserted after stack initialization and `SEI`. It:

1. Clears the PT2-PT5 bits in `TIOS` and `OC7M` for GPIO operation.
2. Sets `/OE` HIGH to disable the register outputs during initialization.
3. Sets DATA, CLK, and LATCH LOW and configures PT2-PT5 as outputs using `DDRT`.
4. Clears `TREE` and sends eight zero bits to the register.
5. Sets `/OE` LOW and calls `TREE_NEXT` to illuminate D1.

The bit operations use mask `$3C` for PT2-PT5 and preserve the other Port T bits.

### 3. Two new subroutines

**`TREE_NEXT`** advances the cumulative pattern. It shifts the current value left, inserts a one in bit 0, stores the result, and calls `TREE_SEND`:

```text
$00 -> $01 -> $03 -> $07 -> $0F -> $1F -> $3F
```

The `$3F` limit prevents advancement beyond six illuminated LEDs.

**`TREE_SEND`** transfers the pattern using GPIO. It holds LATCH LOW, sends eight bits most significant bit first, pulses CLK for each bit, then pulses LATCH HIGH to update the outputs together. The inserted `NOP` instructions provide short setup and hold intervals.

The routines save and restore the accumulator values they use. `TREE_NEXT` preserves A; `TREE_SEND` preserves A and B. Neither uses X or Y. All calls come from the main program; the existing ISRs do not call them.

### 4. Calls at the progress milestones

Calls to `TREE_NEXT` were added after password acceptance, at the task-entry points, and immediately before the final `FOREVER` loop.

Since Task 1 and Tasks 2-3 repeat, their entry sections include guards:

- `ENTER_TASK1` advances only when `TREE = $03`.
- `ENTER_TASK23` advances only when `TREE = $07`.

These checks prevent repeated task cycles from lighting D5 or D6 prematurely.

### 5. Early PB1 handling

The new `T4_TREE` block advances the pattern to `$1F` before the scrolling message starts. If PB1 is pressed before an earlier milestone occurs, the missing LEDs turn on in order, approximately 50 ms apart, using the existing `Delay50` routine.

At the end of Task 4, one final call advances the pattern to `$3F`. All six tree LEDs remain on during the final infinite loop.

### 6. Label consistency and comments

The RAM label `mode` was changed to `MODE` to match its existing references. Comments were added for the tree wiring, initialization, milestone calls, guards, and serial transfer routines.

## Hardware interface

| Signal | MCU / board connection | SN74HC595 pin |
| --- | --- | --- |
| DATA | PT2 / J6 M50 | 14, SER |
| CLK | PT3 / J6 M52 | 11, SRCLK |
| LATCH | PT4 / J6 M54 | 12, RCLK |
| Output enable | PT5 / J6 M56 | 13, /OE |

Pins 16 and 10 connect to the same regulated +5 V rail; pin 8 connects to common ground. Each LED uses its own 2.2 kOhm resistor. A 100 nF capacitor connects across pins 16 and 8. DATA, CLK, and LATCH each have a 10 kOhm pull-down; `/OE` has a 10 kOhm pull-up. Pins 6, 7, and 9 are left unconnected.

## Integration and verification

The original password check, ADC tasks, LCD routines, timer settings, interrupt handlers, and vectors are retained. The tree uses Port T GPIO, while the LCD continues using SPI0. Tree updates follow program milestones. The existing 2 MHz bus assumption also applies to the early-ending `Delay50` intervals.

Source-level simulation with hardware behavior stubbed checked the cumulative output patterns, repeated task cycles, early PB1 requests, eight clock pulses per transfer, and accumulator preservation. CodeWarrior compilation and physical board testing are still required.
