# Space Invaders Infinity Gene — native PC recomp

A static recompilation of the Xbox 360 XBLA build (title `58410A4D`) to a native
x86-64 executable using the [ReXGlue SDK](https://github.com/rexglue/rexglue-sdk) v0.8.0
and [360tools](https://github.com/sp00nznet/360tools). No emulator: the game's PowerPC
code is translated to C++ and compiled.

**No game data is included.** The build script recompiles from your own copy of the package.

## Status (tested on Linux, software Vulkan)

Boots → loading → title → Xbox LIVE / storage prompts → main menu → game menu →
stage select → **Stage 0 playable** (formation, enemy fire, player ship, shooting).
Sound effects go through XAudio2 → SDL audio. The **soundtrack** (WMA via the system music
player) and the **Bonus Stages DLC** work with the SDK patches below. Both were tested on Linux:
the game requests and loops its BGM, and it mounts all three DLC packs.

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
3. **DLC (optional):** add the Bonus Stages `.7z` files (3-1 to 3-6, 4-1 to 4-6, 5-1 to 5-6).
   They're copied into `dlc\` and installed into the game the next time it starts.
4. **Builds** with a live log and progress bar. The first build compiles the ReXGlue SDK
   (30-60 min). After that, rebuilds skip anything already done.
5. **Play (controller)** / **Play (keyboard)** once it's built.

Logs are saved in `logs\`. If a build fails, fix the cause and press Build again. It carries
on from where it stopped.

### Automatic updates

Every time you open `SPCINGENE Builder.bat`, it first updates itself and the project from
this GitHub repo. A small "checking for updates" box shows while it does.

- The repo is private, so the first update shows a **Sign in to GitHub** window from Git
  Credential Manager. After that it's remembered and updates are silent.
- The first time, a folder downloaded as a zip is turned into a git checkout.
- Only repo files change. Your game files, SDK, builds, DLC, saves, logs and settings are
  never touched. If you've edited repo files yourself, they're copied to
  `local-changes-backup\<date>\` first.
- If an update changes anything that needs a rebuild, the Builder says so. Press **Build** and
  it rebuilds only what changed.
- Offline, no git, or sign-in cancelled? The Builder just opens as it is.
- To switch updates off, create an empty file called `tools\disable-auto-update`. The log is
  `logs\update.log`.

### Command line

```
winget install LLVM.LLVM Kitware.CMake Ninja-build.Ninja Git.Git Python.Python.3.12
winget install Microsoft.VisualStudio.2022.BuildTools --override "--add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --passive --wait"
powershell -ExecutionPolicy Bypass -File .\build-windows.ps1 -Package "<path>\Space Invaders - Infinity Gene (World) (XBLA).7z" -Dlc "<dlc1>.7z|<dlc2>.7z|<dlc3>.7z"
```

Then run `SpaceInvadersIG\Play-Controller.bat` or `Play-Keyboard.bat`.

### In game

Saving is automatic and invisible: press Start and you go straight to the main menu. The
game creates its save the first time and loads it after that, with no Xbox LIVE, storage or
"create save data?" prompts. Progress auto-saves like on the 360, to a normal folder:

```
userdata\B13EBABEBABEBABE\58410A4D\00000001\SPACE_INVADERS_INFINITY_GENE_SAVEDATA\gamedata.bin
```

Back that folder up to keep your progress, or copy it to another PC or Steam Deck build.
Prompts that need a real decision (such as "save data may be corrupted") still appear. To get
the original prompts back, add `--siig_show_boot_prompts=true` to the launch file.

Keyboard: Space = A/fire, Shift = B, A/D = move, arrows = d-pad, Esc = Start.

### Display

The game draws 1280x720; the port renders it at a multiple of that and scales it to your
screen. Pick settings with the Builder's **Display...** button, or edit
`SpaceInvadersIG\display.toml`:

| Setting | Options |
| --- | --- |
| Preset | Desktop, Handheld (Steam Deck, Legion Go S), Low power (N100 and similar), Custom |
| Internal resolution (`siig_resolution`) | `auto` (default), `1`-`4`. Auto picks 2x on 1080p and 1440p screens, 3x on 4K |
| Scaling filter (`present_effect`) | `bilinear`, `cas` (sharpening; default), `fsr` (upscaling, best at 1x) |
| Anti-aliasing (`swap_post_effect`) | `none`, `fxaa`, `fxaa_extreme` |
| `fullscreen`, `vsync`, `siig_remember_window` | `true` / `false` |

In game, **Alt+Enter** or **F11** switches fullscreen. The window opens at about 5/6 of your
screen height the first time and remembers its size after that (`window.toml`; the Builder's
"Reset size" deletes it). On Linux (Vulkan), Auto stops at 2x unless you set
`siig_auto_scale_max`, because some Vulkan drivers can't allocate the 3x buffers.

**In game:** **F1** (or **Back+Start** on a pad) opens a settings menu with the same options
plus Benchmark and Quit game,
usable with keyboard or pad; the game gets no input while it's open. Fullscreen, vsync and
the frame counter apply at once, the rest next time you start the game. **F2** shows the
frame counter. **F5** (or "Benchmark" in the menu) records 60 seconds of play, then shows the
average fps, 1% low and worst frame, and adds a line to `logs\benchmark.txt`, which is handy
for comparing presets on a handheld or a mini PC.

The **Low power** and **Handheld** presets also switch on `siig_fast_render_targets`, the
lighter way of emulating the 360's video memory. It mainly matters on Intel graphics under
Windows (an N100, say), where the runtime otherwise picks the slower, more accurate path. If
something draws wrong on that preset, switch the preset to Custom and turn it back off in
`display.toml`.

**Music mode** opens and shows "There are no playlists", as a 360 with no music would. Playing
stages from your own music is planned (see the modern features plan).

## Build on Linux (Steam Deck, Legion Go S, desktop)

```sh
git clone https://github.com/somethingthatdoesntdoxme/SPCINGENE.git && cd SPCINGENE
./build-linux.sh --package ~/Downloads/game.7z --dlc ~/Downloads/dlc1.7z --dlc ~/Downloads/dlc2.7z
```

On **SteamOS** run that from Desktop Mode (Konsole). SteamOS has no compilers, so the script
builds inside an Ubuntu 24.04 container using podman (part of SteamOS), downloading about
1.5 GB the first time. Nothing gets installed on the system itself. Then it:

- adds **Space Invaders Infinity Gene** to Steam (it shows under Non-Steam in Game Mode) and
  to the desktop menu;
- sets the **Handheld** preset (native 720p + FSR, fullscreen).

On other distros it builds natively if Clang 20+, CMake, Ninja, patchelf and the GTK3/X11/ALSA/
PulseAudio dev packages are there (the script prints the install command if not), or in a
container with `--container`.

Compile jobs are capped by free RAM (about 2.5 GB each) so 16 GB handhelds don't run out of
memory; override with `--jobs N`.

The result is **`SpaceInvadersIG-linux/`**, a self-contained folder: the game, the libraries
it needs (not the system ones like graphics drivers), your game data, DLC and saves.
`play-controller.sh` and `play-keyboard.sh` start it. Copy the folder to another x86-64 Linux
machine and it runs there too. It needs glibc 2.38 or newer (current SteamOS and Batocera have that).

### Batocera (e.g. an N100 mini PC)

Build on the Deck or a Linux PC, copy `SpaceInvadersIG-linux` to the Batocera share
(`\\BATOCERA\share\roms\ports\`), then on Batocera (F1 > Applications > xterm, or SSH):

```sh
bash /userdata/roms/ports/SpaceInvadersIG-linux/install-batocera.sh
```

It appears under **Ports**. Back+Start opens the settings menu (pick the **Low power** preset on
an N100; "Quit game" is in there too), and Hotkey+Start quits. LibreELEC/Kodi support is
planned (it has no desktop to run on yet).

## What it took (beyond `rexglue init` + `codegen`)

- **setjmp/longjmp** (`setjmp_address`/`longjmp_address` in the manifest). The game's
  setjmp starts with a conditional `bnectr` hook; codegen ended the function there, so
  setjmp returned junk and the Squirrel script compiler took its error path on every
  script → `strlen(NULL)` → endless fault loop on a black screen.
- **5 function hints.** One `UnresolvedCall` at codegen, plus four indirect-call targets
  found at runtime ("Call to invalid or unregistered function").
- **`--license_mask=1`** unlocks the full game instead of the trial.
- **Linux/Steam Deck only:** `patches/sdk/0001-posix-suspended-thread-race.patch` fixes
  a lost-wakeup race in the SDK's POSIX threads. A thread created suspended could miss
  its `ResumeThread`, hanging the loading screen. Windows uses native
  `CREATE_SUSPENDED`, so it isn't affected. On Linux, build the SDK with that patch
  applied, and if you run under PulseAudio set `SDL_AUDIO_DRIVER=pulseaudio`.

## Music and DLC (SDK patches)

The build applies the patches in `patches/sdk/` to the ReXGlue SDK, in order, and rebuilds it
when they change:

- **`0002-xmp-title-playlist-music`:** the soundtrack. The game doesn't play its BGM itself.
  It registers each WMA track in `Media\BGM` as a playlist for the Xbox's system music player
  (XMP) and asks the system to play it. The SDK's XMP was a stub that logged "Playlist playback
  not supported", so there was no music. The patch adds a real player: a small ASF demuxer,
  FFmpeg's WMA v2 decoder (already in the SDK) and its own SDL audio stream, with pause,
  resume, stop, next/previous, volume and repeat.
- **`0003-dlc-path-install`:** a `--dlc_path` option. Marketplace packages found there are
  installed on first use, with their licence headers, into
  `userdata\0000000000000000\58410A4D\00000002\`. DLC listing also now uses that shared
  folder, matching how DLC is opened.
- **`0004-overlapped-enumerate-errors`:** saving. An empty async content enumeration completed
  with a bare "no more files" result, where the 360 returns "function failed" with
  "no more files" as the extended error. The game read that as a broken storage device, so it
  never got as far as creating a save and kept asking for a storage device.
- **`0005-alt-enter-on-windows`:** Windows sends Alt+Enter as a "system key" the SDK ignored;
  the patch passes it to the game so it can toggle fullscreen.
- **`0006-builtin-cas-fsr`:** the CAS and FSR 1 output filters. Their shaders are already
  compiled into the SDK but were only switched on with the full FidelityFX SDK (a big download
  whose build needs a Windows-only tool). The patch switches them on without it.
- **`0007-music-mode-playlist-enumerator`:** Music mode crashed. The game lists your music
  playlists through `XamCreateEnumeratorHandle` and XMP message `0x00070025`, which were a stub
  returning an error and missing. The game then used a junk size from the failed call. Both
  now report an empty playlist list.
- **`0008-guest-swap-counter`:** counts the frames the game presents (`VdSwap`), for the
  frame counter and benchmark.
- **`0001-posix-suspended-thread-race`:** Linux/Steam Deck only (see below).

On top of that, `siig/src/save_hooks.cpp` (game-specific) answers the boot flow's
LIVE/storage/new-save prompts automatically. It hooks the prompt function `sub_82198618` and
completes each prompt as if the player had picked the sensible option, and releases the
prompt's text so only the empty "Information" box (the same one "Loading data..." uses) shows
for its last few frames.

The launch files run the game with `--dlc_path=dlc` and `--user_data_root=userdata`, so saves,
DLC and the shader cache all stay inside this folder.

## If it crashes with "Call to invalid or unregistered function at guest address 0x…"

Add that address under `[entrypoint.functions]` in `siig/siig_manifest.toml` as
`0xADDRESS = {}`, then re-run the build script. Only codegen and the game build re-run.
