# Space Invaders Infinity Gene — native PC recomp

A static recompilation of the Xbox 360 XBLA build (title `58410A4D`) to a native
x86-64 executable using the [ReXGlue SDK](https://github.com/rexglue/rexglue-sdk) v0.8.0
and [360tools](https://github.com/sp00nznet/360tools). No emulator: the game's PowerPC
code is translated to C++ and compiled.

**No game data is included.** The build script recompiles from your own copy of the package.

## Status (tested on Linux, software Vulkan)

Boots → loading → title → Xbox LIVE / storage prompts → main menu → game menu →
stage select → **Stage 0 playable** (formation, enemy fire, player ship, shooting).
Music/SFX go through XAudio2 → SDL audio.

The Windows build uses the same generated code and manifest but hasn't been run yet.

![Stage 0 running natively](docs/stage0-gameplay.png)

## Build on Windows

### The easy way: SPCINGENE Builder

Double-click **`SPCINGENE Builder.bat`**. It opens a window that:

1. **Checks the build tools:** Git, Python 3, CMake, Ninja, LLVM/Clang 20+ and the VS 2022
   C++ build tools. Each one gets a tick or a cross, and **Install missing tools** fetches the
   missing ones with `winget`. Windows will ask for admin rights, and the VS Build Tools can take 10-20 minutes.
2. **Asks for your game package:** the XBLA `.7z` as downloaded, or the extensionless
   file from `58410A4D\000D0000\` if you've already unpacked it.
3. **Builds** with a live log and progress bar. The first build compiles the ReXGlue SDK
   (30-60 min). After that, rebuilds skip anything already done.
4. **Play (controller)** / **Play (keyboard)** once it's built.

Logs are saved in `logs\`. If a build fails, fix the cause and press Build again. It carries
on from where it stopped.

### Command line

```
winget install LLVM.LLVM Kitware.CMake Ninja-build.Ninja Git.Git Python.Python.3.12
winget install Microsoft.VisualStudio.2022.BuildTools --override "--add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --passive --wait"
powershell -ExecutionPolicy Bypass -File .\build-windows.ps1 -Package "<path>\Space Invaders - Infinity Gene (World) (XBLA).7z"
```

Then run `SpaceInvadersIG\Play-Controller.bat` or `Play-Keyboard.bat`.

### In game

At the prompts, choose **Continue without connecting** and **Continue without selecting**.
There's no Xbox LIVE profile, so saves aren't kept yet.

Keyboard: Space = A/fire, Shift = B, A/D = move, arrows = d-pad, Esc = Start.

## What it took (beyond `rexglue init` + `codegen`)

- **setjmp/longjmp** (`setjmp_address`/`longjmp_address` in the manifest). The game's
  setjmp starts with a conditional `bnectr` hook; codegen ended the function there, so
  setjmp returned junk and the Squirrel script compiler took its error path on every
  script → `strlen(NULL)` → endless fault loop on a black screen.
- **5 function hints.** One `UnresolvedCall` at codegen, plus four indirect-call targets
  found at runtime ("Call to invalid or unregistered function").
- **`--license_mask=1`** unlocks the full game instead of the trial.
- **Linux/Steam Deck only:** `patches/rexglue-posix-suspended-thread-race.patch` fixes
  a lost-wakeup race in the SDK's POSIX threads. A thread created suspended could miss
  its `ResumeThread`, hanging the loading screen. Windows uses native
  `CREATE_SUSPENDED`, so it isn't affected. On Linux, build the SDK with that patch
  applied, and if you run under PulseAudio set `SDL_AUDIO_DRIVER=pulseaudio`.

## If it crashes with "Call to invalid or unregistered function at guest address 0x…"

Add that address under `[entrypoint.functions]` in `siig/siig_manifest.toml` as
`0xADDRESS = {}`, then re-run the build script. Only codegen and the game build re-run.
