# Zero Tolerance for Atari Jaguar

[Français](README.md) | **English**

An unofficial Atari Jaguar port of *Zero Tolerance*, the first-person shooter released on the Mega Drive /
Genesis in 1994.

The original game logic is kept: its 68000 code is translated automatically for the Jaguar. Graphics, sound
and hardware access are rewritten:

- full-screen 3D view, 320×200 in 16-bit colour, drawn by the GPU and the blitter, with smoothed textures
  and sprites;
- 2D screens (title, menus, briefings) identical to the original;
- music, sound effects and voices played by the DSP, with a simpler tone than on the Mega Drive;
- progress saved in the cartridge EEPROM;
- NTSC and PAL.

**No ROM, graphics or sound data from the game is provided here.** You need your own copy of the Mega Drive
version.

## Status

The game is playable in emulators, and all 44 levels have been checked. **It has not been tried on a real
console yet.** In an emulator set to the console's speed (NTSC), the three levels measured run at 18 to 22
frames per second. Long corridors are slower.

## Building the ROM

You need Windows and:

- Python 3.12 and the `z80dis` package (`pip install z80dis`);
- [JagStudio](https://jagstudio.reboot-games.com/), for the `rmac` assembler and the `rln` linker;
- the ROM `Zero Tolerance (USA, Europe).md` (2 MB, SHA-1 `d6d9733a619ba6be0dd76591d8dec621e4fdc17e`), in
  this folder or its parent.

In PowerShell:

```powershell
$env:JAGSTUDIO = "C:\path\to\jagstudio\buildfiles"
python build.py
```

The cartridge image (4 MB) is `build\zt.j64`. If the Mega Drive ROM is somewhere else, give its path in the
`ZT_MDROM` variable.

| Command | Effect |
|---|---|
| `python build.py --norecomp` | faster: does not translate the game code again |
| `python build.py --release` | also copies the ROM, with the date in its name, to `..\output` |
| `$env:ZT_DIAG = "1"` before `build.py` | diagnostic ROM: speed and error codes on screen |

## Controls

| Jaguar | Action |
|---|---|
| D-pad | move forward and back, turn |
| B | fire |
| A, C | Mega Drive A and C actions |
| Pause or Option | Start (map, skip screens) |
| * + # + Option, on the title screen | erase the save |

## Testing on a console

Tests on a real Jaguar are welcome. The [test sheet](docs/FICHE_TEST.md) (in French) explains what to look at
and what to write down.

## What is in the repository

| Folder | Contents |
|---|---|
| `src/` | Jaguar code: 68000, GPU and DSP |
| `tools/recomp/` | translator for the game's 68000 code |
| `tools/z80recomp.py` | translator for the Z80 sound driver |
| `tools/assets/` | texture conversion |
| `tools/` | tests and measurements in emulators |
| `analysis/` | disassembler, and the execution traces read by the translator |
| `docs/` | in French: [plan](docs/PLAN.md), [progress log](docs/AVANCEMENT.md), [code translation](docs/RECOMP.md), [memory map](docs/RAM_MAP.md), [2D renderer](docs/PLAN_2D_CALQUES.md) |

The checks also need `numpy`, `pillow`, `capstone` and emulators (MAME, jagrun, Virtual Jaguar). Their default
paths are those of the development PC; change them with the `MAME`, `JAGROMS`, `JAGRUN` and `VJAG` variables.
Each tool describes its usage at the top of its file.

## Licence

The code in this repository is in the public domain ([Unlicense](LICENSE)). This does not cover the game:
*Zero Tolerance* and its data still belong to their rights holders. This project is not affiliated with them
or with Atari.
