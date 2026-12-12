# Omarchy-iMac2019-CS8409

Internal speaker audio for the **Apple iMac19,1 (Retina 5K, 27-inch, 2019)** running
**Omarchy** (Arch Linux): a self-written driver for the iMac's Cirrus Logic CS8409 audio
bridge, plus the PipeWire set-up that makes the four speakers sound like they do in macOS.

**Status (12 December 2026):** working and sounding right on this iMac, on Omarchy 4.6.1
with kernel `7.3.6-17-omarchy`. The sound set-up was rebuilt from scratch with
`tools/setup-sound.sh` and came out identical to the working set-up.

| | Out of the box | With this repository |
|---|---|---|
| Internal speakers (2 tweeters + 2 woofers) | silent: the stock driver never sets up the amplifiers | **working** |
| YouTube / 48 kHz sound | distorted | **clean**: PipeWire runs at 44.1 kHz |
| Stereo on all four speakers | tweeters only (thin) | **working**: 4-channel profile + upmix |
| Apple's speaker tuning (crossover + EQ) | none (flat) | **working**: built from macOS's `layout16.xml.zlib` |
| Loudness | quiet even at 100% | **loudness 12** + limiter; volume keys work normally |
| Headphone jack, microphones | not working | not done yet |

---

## Reinstalling: the whole thing, start to finish

About 15 minutes. You need an internet connection (Ethernet, phone USB tethering, or Wi-Fi
set up with the [Wi-Fi guide](https://github.com/claytonbp/omarchy-imac2019-bcm4364)).

### Before you wipe

Keep the **`MACBACKUP` USB stick**: it's the permanent backup for this set-up. It holds:

```
MACBACKUP/CS8409/Omarchy-iMac2019-CS8409/                              a copy of this repository
MACBACKUP/01-firmware/Audio/AppleHDA-kext/Resources/layout16.xml.zlib  Apple's tuning file
```

Apple's tuning file is Apple's, so it is *not* in this repository and can't be downloaded;
the stick is the only place it is kept.

(From macOS it's in `/System/Library/Extensions/AppleHDA.kext/Contents/Resources/`.)
Without it everything still works, with a simpler equaliser instead of Apple's tuning.

### 1. Install Omarchy and update

Install Omarchy as normal, then:

```bash
sudo pacman -Syu
```

and **reboot**, so the running kernel matches its headers.

### 2. Install the driver

Get this repository, **either** from GitHub:

```bash
sudo pacman -S --needed git
cd ~
git clone https://github.com/claytonbp/Omarchy-iMac2019-CS8409.git
cd Omarchy-iMac2019-CS8409
```

**or** from the `MACBACKUP` stick. Don't run it on the stick itself: the stick is exFAT,
which can't store the "executable" flag, so scripts there give "Permission denied". Copy it
to your home folder, check it, and restore the flags:

```bash
cp -r /run/media/$USER/MACBACKUP/CS8409/Omarchy-iMac2019-CS8409 ~/
cd ~/Omarchy-iMac2019-CS8409
sha256sum -c --quiet SHA256SUMS && echo "COPY OK"
chmod +x install.sh tools/*.sh
```

`COPY OK` means every file is there and undamaged (a `FAILED` line names one that isn't).
If the stick isn't under `/run/media/$USER/MACBACKUP`, `lsblk -o NAME,LABEL,MOUNTPOINTS`
shows where it is.

Then install (this needs the internet either way: it downloads the build tools and headers):

```bash
sudo ./install.sh
```

`install.sh` checks this is the iMac's CS8409 (subsystem `0x106b1000`) and a 7.2 or 7.3
kernel, installs the build tools, kernel headers and `swh-plugins` (the limiter), builds the
driver through **DKMS** as `cs8409-apple/0.9` (so it's rebuilt by itself after kernel
updates) and installs `/etc/modprobe.d/cs8409-apple.conf`.

**Reboot.** The new driver loads at boot.

### 3. Check the driver

```bash
./tools/check.sh
```

Look for `Codec: Cirrus Logic CS8409/CS42L83` (the `/CS42L83` means the Apple path is
active) and `cs8409-apple/0.9, <kernel>, x86_64: installed`. Optionally,
`sudo ./tools/tone-test.sh` plays a quiet beep on each speaker in turn (left tweeter, right
tweeter, left woofer, right woofer).

### 4. Set up the sound (one command)

Plug in the USB stick, then as your **normal user** (no `sudo`):

```bash
bash tools/setup-sound.sh
```

It finds `layout16.xml.zlib` on the stick by itself (or give the path:
`bash tools/setup-sound.sh /run/media/$USER/MACBACKUP/01-firmware/Audio/AppleHDA-kext/Resources/layout16.xml.zlib`)
and does everything in the next section: the distortion fix, all four speakers, Apple's
tuning, loudness 12 and the volume set-up. Sound stops for a moment a few times while
PipeWire restarts. It ends with:

```
OK: rate 44100, channels 4 (no distortion).
...
Imported Apple's speaker tuning: 75 filters, tweeter delay 8 samples.
...
Equaliser: Apple's tuning (macOS layout 16) + your settings: bass 0.0 dB, treble 0.0 dB, loudness 12.0 dB
Default output: imac_eq
  iMac Speakers (EQ) volume: 100%   (should stay at 100%)
  speakers' own volume:      ...%   (your volume control: volume keys / Omarchy audio panel)
```

Then use the volume keys as normal. **Done.** Everything is kept after a reboot.

---

## Sound set-up: what each part fixes

`setup-sound.sh` does these four things. They're explained here so they can be checked,
redone or undone by hand.

### 1. The distortion on YouTube: PipeWire at 44.1 kHz

**Symptom:** the speakers sounded distorted on YouTube and most video.
**Cause:** the driver sets the CS8409's speaker clocks up for 44.1 kHz, the rate macOS uses.
PipeWire normally runs at 48 kHz (YouTube's rate), and at 48 kHz the sound distorts.
**Fix:** PipeWire runs at 44.1 kHz only and converts everything else first.
[`config/pipewire/50-imac-rate.conf`](config/pipewire/50-imac-rate.conf) goes in
`~/.config/pipewire/pipewire.conf.d/`:

```
context.properties = {
    default.clock.rate          = 44100
    default.clock.allowed-rates = [ 44100 ]
}
```

**Check** while something plays: `cat /proc/asound/card0/pcm0p/sub0/hw_params` shows
`rate: 44100 (44100/1)` and `channels: 4`. (It says `closed` when nothing is playing.)

### 2. All four speakers: 4-channel profile + upmix

There's a tweeter and a woofer on each side, on four channels: tweeters on front-left/right,
woofers on rear-left/right. PipeWire's stereo profile only drives the tweeters, which sounds
thin. So the card uses its **Analog Surround 4.0** profile, and
[`config/pipewire/50-imac-upmix.conf`](config/pipewire/50-imac-upmix.conf) (in both
`~/.config/pipewire/client.conf.d/` and `~/.config/pipewire/pipewire-pulse.conf.d/`) lets
stereo reach the rear channels:

```bash
pactl set-card-profile alsa_card.pci-0000_00_1f.3 output:analog-surround-40+input:analog-stereo
```

WirePlumber remembers the profile after a reboot.

### 3. Apple's tuning from `layout16.xml.zlib`

Without it the speakers sound **flat**: tweeters and woofers play the same full-range sound
and nothing shapes it for these speakers. macOS's `AppleHDA.kext` holds a speaker tuning per
Mac model, and `layout16.xml.zlib` is the one for this iMac's CS8409. Decoded, its speaker
chain is:

| Stage in macOS | Copied here? |
|---|---|
| EQ on the stereo input: 60 Hz high-pass + 10 filters per side | **yes, exactly** |
| Compressor, loudness contour, two-band compressor | approximated by **loudness + limiter** |
| Level, then split into tweeters and woofers | **yes** |
| Woofer EQ: low-pass at ~1.4 kHz (crossover) + about 12 filters per side | **yes, exactly** |
| Tweeter EQ: high-pass at ~3 kHz (crossover) + 8 filters per side | **yes, exactly** |
| Level per speaker pair, 8-sample tweeter delay | **yes** |
| "BuzzKill" (turns down woofer rattle at high levels) | no |

75 filters in all. To apply it on its own:

```bash
bash tools/eq.sh apple /path/to/layout16.xml.zlib
```

[`tools/eqgen.py`](tools/eqgen.py) reads the file and builds the same chain as a PipeWire
filter-chain: a new output, **iMac Speakers (EQ)**, in front of the speakers, made the
default. Apple's numbers are saved privately in `~/.config/pipewire/imac-apple-tuning.json`,
and the chain in `~/.config/pipewire/pipewire.conf.d/60-imac-eq.conf`.

### 4. Loudness 12, and how volume works on Omarchy

Apple's chain plays about 7 dB below full scale (macOS adds that back with its compressor),
and the iMac's chip has no volume control of its own, so YouTube was **too quiet**. Two
things fixed it:

- **Loudness 12** (the maximum) raises everything by 12 dB, and a look-ahead limiter on each
  speaker pair keeps the loudest peaks at −1 dB of full scale, so it can't clip:
  ```bash
  bash tools/eq.sh 0 0 12      # bass 0, treble 0, loudness 12 (Apple's tuning stays)
  ```
- **The EQ output stays at 100%.** Omarchy's volume keys and audio panel don't change a DSP
  output like "iMac Speakers (EQ)": they look through it and change the **speakers' own
  volume** instead (`omarchy-audio-output-sink`). If the EQ output is below 100%, everything
  stays quiet whatever the volume keys say. That was the cause here: the EQ output had been
  left at 30%. `eq.sh` now keeps it at 100%.

```
app → iMac Speakers (EQ) [kept at 100%] → Apple EQ + crossover + loudness + limiter
    → speakers' own volume [your volume keys, up to 100%] → driver → 4 amplifiers
```

**Keep the speakers' own volume at or below 100%.** The volume keys stop at 100%, but
scrolling in Omarchy's audio panel goes up to 150%, and above 100% the sound clips after the
limiter.

If it ever goes quiet again, `bash tools/eq.sh` shows both volumes and
`bash tools/eq.sh fixvol` puts the EQ output back to 100%.

### Keeping the stick's copy up to date

After changing this repository on GitHub, refresh the copy on the stick (it replaces only
the `CS8409/Omarchy-iMac2019-CS8409` folder; nothing else on the stick is touched):

```bash
S=/run/media/$USER/MACBACKUP
U="$S/CS8409/Omarchy-iMac2019-CS8409"
rm -rf /tmp/cs8409-usb && git clone -q --depth 1 https://github.com/claytonbp/Omarchy-iMac2019-CS8409.git /tmp/cs8409-usb && rm -rf /tmp/cs8409-usb/.git
rm -rf "$U" && mkdir -p "$U" && cp -r /tmp/cs8409-usb/. "$U"/ && sync
(cd "$U" && sha256sum -c --quiet SHA256SUMS && echo "USB COPY OK")
```

### Adjusting later

```bash
bash tools/eq.sh                 # show the setting and both volumes
bash tools/eq.sh 3 1 12          # bass +3 dB (woofers), treble +1 dB (tweeters), loudness 12
bash tools/eq.sh fixvol          # EQ output back to 100%, speakers capped at 100%
bash tools/eq.sh apple off       # Apple's tuning off (simple equaliser)
bash tools/eq.sh off             # equaliser off: speakers play directly
```

Ranges: bass and treble −12 to +8 dB, loudness 0 to 12 dB. If the woofers rattle at high
volume, lower the bass or the loudness.

---

## Troubleshooting

| Symptom | Fix |
|---|---|
| Silent; `check.sh` shows `Cirrus Logic CS8409` without `/CS42L83` | Reboot after `install.sh`; check `dkms status` shows `installed` for the running kernel. |
| Silent after a kernel update | Kernel 7.4 and later aren't checked yet, so DKMS skips them on purpose. See [INSTALL.md, Kernel updates](INSTALL.md#kernel-updates). |
| Distorted sound | PipeWire isn't at 44.1 kHz: check `~/.config/pipewire/pipewire.conf.d/50-imac-rate.conf` exists, or rerun `bash tools/setup-sound.sh`. |
| Thin, no bass | The card is on its stereo profile: rerun `bash tools/setup-sound.sh`. |
| Flat | Apple's tuning isn't on: `bash tools/eq.sh` should say `Apple's tuning (macOS layout 16)`. Rerun `setup-sound.sh` with the USB stick plugged in. |
| Quiet even at 100% | `bash tools/eq.sh fixvol`, and check loudness is 12 with `bash tools/eq.sh`. |
| No sound after `eq.sh` | `bash tools/eq.sh off`, then look at `journalctl --user -u pipewire -b \| tail -20`. |

More in [INSTALL.md, Troubleshooting](INSTALL.md#troubleshooting).

## What's in here

| Path | What it is |
|---|---|
| [`install.sh`](install.sh) | Driver installer (with `sudo`): build tools, headers, driver via DKMS, modprobe settings |
| [`tools/setup-sound.sh`](tools/setup-sound.sh) | Sound set-up (normal user): 44.1 kHz, 4 channels, Apple's tuning, loudness, volume |
| [`tools/eq.sh`](tools/eq.sh), [`tools/eqgen.py`](tools/eqgen.py) | The equaliser: Apple's tuning, bass, treble, loudness |
| [`INSTALL.md`](INSTALL.md) | Detailed step-by-step reference: each step by hand, kernel updates, removal |
| [`driver/`](driver/) | The driver source: Linux 7.2.15 CS8409 files + [`cs8409_apple.c`](driver/src/codecs/cirrus/cs8409_apple.c) |
| [`config/`](config/) | modprobe settings, and the PipeWire 44.1 kHz and upmix settings |
| [`tools/`](tools/) | Check, test and capture scripts ([`tools/README.md`](tools/README.md)) |
| [`docs/hardware-map.md`](docs/hardware-map.md) | Every chip, address, register and value measured on this iMac |
| [`docs/how-it-was-found.md`](docs/how-it-was-found.md) | How the driver was worked out, version by version |
| [`docs/chat-transcript.md`](docs/chat-transcript.md) | The conversation in which the driver was built |
| [`logs/`](logs/) | Raw diagnostic output and register captures |
| [`SHA256SUMS`](SHA256SUMS) | Checksums of every file, to check a copy: `sha256sum -c --quiet SHA256SUMS` |

## How the driver works, briefly

The iMac's audio runs through a Cirrus Logic **CS8409** HDA bridge. Behind it, on the
bridge's own I2C bus, sit a **CS42L83** headphone codec and four **TI TAS5764L** amplifiers
(left/right tweeter, left/right woofer). Linux's stock `snd-hda-codec-cs8409` driver only
knows Dell's wiring of the same bridge, so on this iMac the amplifiers are never set up.

This driver adds an Apple path, matched on the codec subsystem ID `0x106b1000`, that:

1. releases the CS42L83 from reset (GPIO1) and brings up the bridge's I2C bus,
2. puts the CS8409 clocks (44.1 kHz) and the four TDM speaker slots into a known idle state,
3. sets up each amplifier (gain, volume, TDM channel) and leaves it switched off,
4. at every playback start, runs the macOS start sequence (slots on, amps on, converter
   sync), and at every stop switches the amps off again.

## Credits

The register values in step 4 come from the macOS-trace notes in
[davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro) (GPL-2.0), and
were confirmed by capturing that driver's state on this machine. See [CREDITS.md](CREDITS.md).
Apple's tuning is read at set-up time from your own copy of macOS's file; none of Apple's
data is in this repository.

## Licence

GPL-2.0, as the driver is derived from Linux kernel sources. See [LICENSE](LICENSE).

**Use at your own risk.** This loads an out-of-tree kernel module and has been tested on
exactly one iMac19,1.
