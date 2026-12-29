# ao486-GUS for Chameleon96

This experimental build uses the newer ao486 fork with the 80487, the Chameleon96 framework from [teiram](https://github.com/teiram/Template_MiSTer_ch96), and a separate PSRAM controller for Gravis UltraSound samples. The board project is based on [teiram’s earlier port](https://github.com/teiram/ao486_MiSTer_ch96). The original DE10 project is still available as `ao486.qpf`.

## Installation

1. Use the Chameleon96 version of Main and a boot image that reserves the upper 256 MiB of DDR3L for FPGA use. An image that lets Linux allocate this memory is unsafe for this core.
2. Install the two-chip APS6404L add-on with the board powered down to use the GUS. Calibration runs independently of the PC. Until both chips pass calibration the GUS returns `FFh` and cannot stall the ISA bus.
3. Put [the dated RBF](releases/) named `ao486-GUS_YYYYMMDD_ch96.rbf` in `_Unstable/`. The original `ao486` release can stay in `_Computer/`. Both use the internal name `AO486` for Main's BIOS loading, drives and shared folder. Check saved settings when switching versions.
4. Use `games/AO486/boot0.rom` and `games/AO486/boot1.rom` with a bootable disk image. The distribution's existing ao486 entry supplies the common support files.
5. For DOS, start with the default CPU speed and `SET ULTRASND=240,7,7,7,7`. Avoid the 15 MHz CPU setting for GUS playback. The GF1 clock cannot reach its normal rate at 15 MHz.

## Memory map

| Host byte address | Use |
| --- | --- |
| DDR3L `00000000–0FFFFFFF` | Linux and Main |
| DDR3L `10000000–1BFFFFFF` | 192 MiB guest window including legacy VGA, BIOS and the shared folder aperture |
| DDR3L `1C000000–1C3FFFFF` | 4 MiB SVGA, shared by the linear aperture at guest `0F800000`, 64 bank selections and framebuffer scanout |
| DDR3L `1C400000–1CFFFFFF` | Unused by the core |
| DDR3L `1D000000–1FFFFFFF` | Reserved for Main video, the scaler at `1E800000` and board services |
| PSRAM `000000–07FFFF` per chip | 1 MiB GF1 RAM. Chip 1 holds the high byte of each word, chip 2 the low byte. Calibration starts at `7FF000` on each chip. |
| FPGA block RAM | Caches, register files, GF1 voice state and peripheral buffers |

Main programs CMOS bytes `35h:34h` in 64 KiB units above 16 MiB. This build translates the large setting from `0E80h` to `0B00h` and keeps the 16 MiB setting at zero. The L2 decoder blocks writes outside guest memory and SVGA. The DDR address mapper also confines speculative fills to the core window.

The GUS uses a fixed 125 MHz PLL. A request toggle transfers each GF1 slot to the QPI controllers. Each read waits for both byte lanes. If necessary the GF1 extends its final clock phase before the CPU/DMA and voice slots change over. A warm PC reset preserves the memory controller and drains an accepted transaction.

## Build and verification

Run `git submodule update --init --recursive` on branch `ch96`. Run `tests/ch96/run.sh` with Icarus Verilog 12 or later and build with `quartus_sh --flow compile ao486_ch96`. The tests use two simulated APS6404Ls, a PLL model and a behavioral voice RAM. The DDR test drives the CPU side of the actual cache and omits unrelated IP. See [the CPU and FPU suite](sim/fpu/README_fpu_tests.md) for additional tests.

The [ch96 workflow](.github/workflows/ch96.yml) builds pushes to this branch using the template's reusable job. Successful builds with passing setup timing publish a UTC-dated RBF to `releases/`. Scheduled and manual triggers require a workflow on the default branch.

## ao486 for MiSTer by Sorgelig

MiSTer port of the ao486 core originally written by Aleksander Osman, which has been greatly reworked with many new features and performance added.

Original Core [repository](https://github.com/alfikpl/ao486)

## Features:
* 486 with optional 80487 FPU
* 192 MiB or 16 MiB of RAM
* SVGA with up to 1280x1024@256, 1024x768@64K, 640x480@16M resolutions
* Sound Blaster 16 (DSP v4.05) and Sound Blaster Pro (DSP v3.02) with OPL3 and C/MS
* High speed UART (3Mbps) internet connection
* MIDI port (dumb and fake-smart modes)
* External MIDI device support (MT32-pi and generic MIDI)
* 4 HDDs with up to 137GB each
* 2 CD-ROMs
* Shared folder support

## How to install

* Create games/ao486/ directory on SD card and copy [boot0.rom](https://github.com/MiSTer-devel/ao486_MiSTer/blob/master/releases/boot0.rom), [boot1.rom](https://github.com/MiSTer-devel/ao486_MiSTer/blob/master/releases/boot1.rom) there.
* For CD images, the typical location is games/ao486/cd/ and you can either have the game folders, or CHD, IMG, ISO, BIN/CUE files in the root for mounting.  The imgset command can be used in DOS to mount/unmount images placed here by passing the exact path.
* For floppy: copy desired floppy raw image with extension **img** to games/ao486/floppy/ directory.  The imgset command can be used in DOS to mount/unmount images placed here by passing the exact path.
* For HDD: create an empty file of desired size with extension **vhd** in ao486 directory (or prepare .vhd file separately with any tool supporting .vhd or hard disk .img files and copy to games/ao486/ folder)
* Boot ao486 and in OSD choose desired floppy, hdd, cd, and boot order.  A valid DOS or supported OS boot is required for the core to boot an OS.  Typical use cases: DOS Install disks on floppy with a clean VHD mounted for HDD. Pre-configured VHDs with OS and programs, Boot CDs, etc.
* Save settings and press "Reset and apply HDD"
* Optional shared folder can be used in conjuction with [MisterFS.exe](https://github.com/MiSTer-devel/ao486_MiSTer/blob/master/releases/drv/misterfs.exe) running as a TSR in your DOS image to exchange files between games/ao486/shared from inside DOS.

HDD image is a raw image with MBR. It can be opened in Windows/Linux by many applications,
so it's possible to prepare a HDD in windows/linux (in most cases you need to work with .img files, then just rename it to .vhd extension)

### Core Speed and Options and Drivers
The default CPU clock is 50 MHz with both caches enabled. All presets and older SYSCTL turbo requests are capped at this clock.  Some games, especially older games, are sensitive to speed and cache so you can change the speed options and cache to fit the game.
Optionally you can use the sysctl.exe program to automatically change these settings before launching your game.  This is especially useful for batch scripts where you want to change those options and then set it back after the game exits.

Core options under Hardware:
* The CPU clock menu offers 50, 15, 30 and 41 MHz.
* 80487 FPU: On, Off (On) - Off behaves as a 486SX
* L1 Cache: On, Off (On)
* L2 Cache: On, Off (On)
* RAM defaults to 192 MiB with a 16 MiB option.

The 80487 uses the full CPU clock through 40.91 MHz and half the CPU clock at 50 MHz.

Optional programs and drivers:  https://github.com/MiSTer-devel/ao486_MiSTer/tree/master/releases/drv
* MISTERFB.DRV/INF: Windows Video Driver
* imgset.exe: Used for mounting fdd, cd, and ide drives. Run 'imgset' for options.
* misterfs.exe:  You will need to copy this file to a VHD and run it using, "misterfs LETTER" where letter is the drive letter you want to mount the shared folder to.  Create a /games/ao486/shared folder and copy your files there. DOS only knows 8.3 names: a file with a longer one shows up with a short name such as LETTER~1.TXT. This allows for file copy from the shared folder and accessable from within dos on a mounted drive.  The tool is basic so it should be mainly used for file copy and not for running programs.
* MFSLFN.VXD/INF: long file names for the misterfs drive in Windows 95. Copy both files to the VHD, right-click MFSLFN.INF, choose Install and restart Windows. misterfs.exe is still needed for DOS. See [sw/MiSTerFS/win95](https://github.com/MiSTer-devel/ao486_MiSTer/tree/master/sw/MiSTerFS/win95).
* modem9x.inf: Used for Windows modem setup.
* mpuctl.exe: tool for sending commands to the optional mt32-pi baremetal synth.  See reference below.
* sbctl.exe: set Sound Blaster configs.  Supported: I5,I7,I10,H5,H1,T4,T6
* sysctl.exe: Used for setting core options and cache referenced above from command line. Usase: SYSCTL SYS/MENU 90Mhz/56Mhz/15Mhz L1+/L1- L2+/L2-

### Gravis UltraSound
Default config: baseport=240, IRQ1=7, IRQ2=7, DMA1=7, DMA2=7. (SET ULTRASND=240,7,7,7,7)
If you changed(sbctl.exe tool) SB IRQ to 7, GUS IRQ1&2 changed to 5.
The two PSRAM chips provide 1 MiB of sample memory. Use at least 30 MHz for playback.

### Sound Blaster
Default config: A220 I5 D1 H5 T6
Supported alternative configs with IRQ 7 or 10 and/or no-HDMA (16bit DMA through 8bit DMA).
Standard SB16 config (diagnose) can be used to set alternative settings, or included sbctl util. Windows driver manages alternative settings by itself when manually configured.

Current implementation supports SoundBlaster Pro specific commands (not available in SB16 originally) as well. Compatible config for SBPro is "A220 I5 D1 T4" in case if some game will require it.

ASP/CSP is not implemented, but some specific commands with dummy replies are added to let Windows driver work.

Simple volume (only master volume) is implemented in mixer so windows volume can be used in additional to standard MiSTer volume control.

### C/MS Audio
C/MS (dual SAA1099) can be enabled in OSD. When enabled it prevents OPL2/3 access on ports 220-223. OPL2/3 still can be accessed on ports 388-38B (AdLib).

### OPL2/3 (Adlib)
OPL2/3 can be accessed as a part of Sound Blaster board at ports 220-223 (if C/MS is not enabled) and 228-229(OPL2 only). However it's recommended to use AdLib ports 388-38B instead.

### MIDI settings:
* address: 330h
* IRQ: 9

### MT32-pi support:
[MT32-pi](https://github.com/dwhinham/mt32-pi) connection is supported through USER I/O port. MT32-pi is automatically detected.
Supported straight and crossed RX<->TX cables.

MT32-pi config and settings are [here](https://github.com/dwhinham/mt32-pi/wiki/MiSTer-FPGA-user-port-connection).

MT32-pi interface board is on [Hardware repository](https://github.com/MiSTer-devel/Hardware_MiSTer)

LCD and buttons are for convenience but not required. Basically only USER I/O connector is required, so it can be assembled without interface board.

### Note:
* Press **WIN+F12** to access **OSD on ao486 core**. F12 alone acts as generic F12 PC key.

### CD-ROM
Currently only data portion of CD is supported. Best image format is ISO, but BIN/CUE and CHD format discs still can be mounted. You just need to mount bin file or if it's multi-file image, then usually first track is data which you need to mount.

IDE 1-0 has special function - it's a placeholder for CD. So you can hot-swap CD images in this drive. Regardless special function this drive also supports HDD images. Once HDD image is loaded upon reboot this drive loses CD placeholder feature.

### Hard Disk and CD-ROM in Windows
Core supports up to 4 HDD images up to 137GB each. Up to 2 CD-ROMs are supported.

Currently due to unknown source of issue Windows works with IDE devices through BIOS. Most likely some BIOS function doesn't supply correct info for Windows drivers.
It doesn't prevent windows from working but you need to keep in mind some specifics:
* Hard disks mounted on Primary IDE (0-0/0-1) need no attentions. They simply work.
* Driver for Secondary IDE (1-0/1-1) have yellow mark. It's recommended to delete this device from device list - it's not used anyway but will be installed every time you start automatic HW detection procedure.
* CD-ROM needs oakcdrom.sys and mscdex.exe added to config.sys and autoexec.bat respectively (you may find them on bootable Window98 CD). Windows will use it to access CD-ROM.
* CD-ROM autostart won't be automatically triggered (because work through BIOS). After replacing image file in CD-ROM you need to refresh the folder with drives (F5) and icon of CD will be changed if provided by image. Autostart will be triggered when you click on CD icon.

### Building core
* Quartus 17.0 doesn't install properly on newer Linux distros, so use Docker instead. Install Docker for your dist https://docs.docker.com/engine/install/
* Download Docker image containing Quartus Lite Edition 17.0 from https://github.com/raetro/sdk-docker-fpga:

        docker pull ghcr.io/raetro/quartus:mister

* Build project
    * After cloning this repo and changing to the directory:

            docker run -it --rm -v $(pwd):/build raetro/quartus:mister quartus_sh --flow compile ao486.qpf

* Access GUI

        docker run --rm -ti --net=host --ipc=host -e DISPLAY=$DISPLAY -v /tmp/.X11-unix:/tmp/.X11-unix --env="QT_X11_NO_MITSHM=1" -v $(pwd):/build raetro/quartus:mister quartus
