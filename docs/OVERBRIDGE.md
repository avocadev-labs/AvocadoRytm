# Avocado Rytm and Overbridge

Elektron Overbridge 2.26.10 is installed: `Overbridge Engine.app` (the USB driver side, publishes the "Analog Rytm"
CoreAudio device and MIDI endpoints), `Analog Rytm.vst3` under `/Library/Audio/Plug-Ins/VST3/Elektron/` and
`Analog Rytm.component`, both universal (x86_64 + arm64), plus the Control Panel. The official plug-in must keep working
next to Avocado Rytm; this note records how the two share the machine and what was tested on 2026-10-31. The Rytm was
not connected that day, so every line marked *hardware* still needs the machine.

## How the two reach the machine

| | Overbridge plug-in | Avocado Rytm |
|---|---|---|
| Transport to the device | Overbridge protocol via the Engine (USB) | CoreMIDI, the endpoints named "Analog Rytm" |
| Audio from the device | Engine → plug-in (multitrack, 48 kHz) | none in the host; optional CUE monitoring opens the CoreAudio device like Rytm.app |
| Notes / CC / NRPN to the device | Live's track MIDI through the plug-in | panel, keyboard and host MIDI in, over CoreMIDI; also mirrored to the plug-in's MIDI out |
| Reads from the device | its own protocol (Total Recall snapshots) | SysEx dumps (global, kit, settings, +Drive listing) over CoreMIDI, as Rytm.app |
| Clock | Live's transport through Overbridge | SYNC: tempo → panel clock, Start/Stop with Live; `CLOCK OUT` sends 24 PPQN when on |

CoreMIDI endpoints accept any number of clients, so both plug-ins send and receive on the same ports without claiming
them. In Overbridge mode the ports belong to the Engine; in plain USB MIDI mode they are the class-compliant device.
Rytm.app has run this way beside the Engine for weeks (its Recorder uses the Overbridge CoreAudio device), which is the
same situation as the plug-in.

## Rules that keep them from fighting

1. **One clock source.** If the Rytm already follows Live through Overbridge (or Live's MIDI sync on the same port), keep
   the panel's `CLOCK OUT` off. Two clocks on one input make the sequencer stutter. SYNC's Start/Stop are the same messages
   Overbridge's transport follow sends; harmless when duplicated, but turn one off if a double Start ever re-triggers
   pattern start *(hardware)*.
2. **Do not route the same notes twice.** A Live track whose MIDI goes to the Overbridge plug-in and, via "Avocado Rytm"
   as MIDI input, also through this plug-in's USB forwarding would hit each pad twice. Pick one path per track.
3. **CUE off inside Live.** Audio already arrives through Overbridge; the panel's CUE would open the same CoreAudio
   device a second time (allowed by CoreAudio, pointless in the DAW). The plug-in never turns Auto CUE on by itself.
4. **Edits made here persist through Overbridge's Total Recall.** Levels, mutes, SOUND page NRPNs and macro changes are
   applied on the machine; Total Recall snapshots the machine when the set is saved, so they come back with the set. The
   two plug-ins never exchange state directly: there is no API for that and none is assumed *(hardware)*.

## Which functions can be kept in step with the official plug-in

Through supported, public mechanisms only (MIDI, the host's transport, the machine itself):

| Function | Synchronised? | How |
|---|---|---|
| Tempo and Start / Stop | yes | both follow Live (SYNC key here, transport follow there) |
| Pads, notes, chromatic play | yes | MIDI to the machine; both plug-ins see what the machine plays |
| Track levels, mutes, solos | yes, via the machine | CC 95 / 94 / 93 change the kit; Overbridge's UI shows the machine's state *(hardware)* |
| SOUND page parameters (CC / NRPN) | yes, via the machine | same path; Overbridge's Total Recall captures the result *(hardware)* |
| Selected track, pad mode, scenes, performance macros | partly | selection by the panel's settings write (unconfirmed on hardware); scenes / macros read from kit dumps, written on the machine |
| Multitrack audio, per-voice stems in Live | no | Overbridge only (REC view records stems from the CoreAudio device outside Live's mixer) |
| Total Recall (kit / pattern / project in the set) | no | Overbridge only |
| Sample transfer | partly | +Drive listing and download here is read-only SysEx; uploads go through Elektron Transfer |
| Overbridge Control Panel settings (Overbridge mode, buffer) | no | the Control Panel |

Avocado Rytm does not provide Overbridge functionality and does not say it does: the panel's REC view records from the
Overbridge CoreAudio device the way Rytm.app does, nothing more.

## Hosting the official plug-in inside Avocado Rytm

Tested with `tools/obprobe` (JUCE's VST3 hosting, the same code a wrapper would use): it scans, instantiates and runs
Elektron's plug-in in-process, reports its buses, parameters, editor and state round trip. Result on 2026-10-31
(Engine running, Rytm not connected):

```
plug-in:      Analog Rytm 2.26.10 by Elektron Music Machines (VST3)
category:     Instrument|Drum|Synth|Samples|External|OnlyRT|NoOfflineProcess · instrument
instantiated: yes            midi: in yes / out yes
input buses:  Sidechain 1/2, 3/4, 5/6, 7/8 (2 ch each)
output buses: Main; BD 1; SD 2; RS/CP 3/4; BT 5; LT 6; MT/HT 7/8; CH/OH 9/10; CY/CB 11/12; Input (2 ch each)
parameters:   5322 (T1 Sample Tune, T1 Sample Fine Tune, … T1 Filter Attack Time, …)
programs:     0              editor: available → made at 1200×708, fixed size
audio:        200 blocks of 512 @ 48 kHz in 6.9 ms, peak 0.0000 (no machine), no non-finite samples
state:        1030 bytes, identical after a set/get round trip
released:     yes
```

So at the API level the official plug-in can be hosted in-process: it loads, exposes 10 stereo output buses (Main, the
eight voice pairs, Input) and 4 sidechain inputs, 5 322 automatable parameters covering the sound engine, makes its
editor, runs its audio callback and round-trips state. Note the parameter count: **Live already automates the Rytm's
sound parameters through Overbridge**; Avocado Rytm's 25 parameters (levels, mutes) are a complement, not a replacement.

What embedding would and would not give, independent of the probe:

- It would put Overbridge's audio buses on our plug-in (we would need 12 outputs and the multi-out layout Live expects),
  draw Elektron's editor inside ours, and store its Total Recall blob inside our state. All of that rides on an
  undocumented coupling to a plug-in that updates on Elektron's schedule, in a host (ours) that must forward every host
  callback the Overbridge plug-in expects (transport, tempo, sample rate changes, bus activation).
- Overbridge allows one plug-in instance per device. An embedded copy plus the user's own Overbridge track would be two,
  and the second silently fails to connect; only one could exist.
- Live, pluginval and auval only validated Avocado Rytm as it is (no hosting). An embedded Overbridge would need the
  whole validation redone with the machine present, and would make the Standalone depend on the Engine.

Decision: **not an architectural requirement, not enabled.** Overbridge stays the official plug-in on its own track for
USB audio, multitrack streaming and Total Recall; Avocado Rytm handles verified MIDI control and its own UI next to it.
The probe stays in `tools/obprobe` so the question can be re-asked against a new Overbridge version.
