# Katana Workbench

A local macOS sound library for the BOSS Katana-50 MkII. It has 26 hand-selected BOSS Tone Exchange listings: 10 metal, 8 fuzz, and 8 distortion. Search by sound, style, creator, or descriptive keyword; save favorites; open the creator's source page; and import a downloaded `.tsl` liveset. Imported files stay byte-for-byte intact and can be exported again. Seven BOSS Tone Central collections remain available in the sidebar.

## Use

Run `./script/build_and_run.sh` from this project directory, or use the Codex Run action. Start with **All sounds** to see downloaded livesets first, followed by the discovery catalogue. **Import downloaded .tsl…** starts in Downloads; imports are copied into the managed library and appear on All sounds automatically. Search includes imported filenames and individual tone names. **View tones** opens a liveset, and **All sounds** returns to the main page. **Metal**, **Fuzz**, and **Distortion** browse the curated catalogue. Ten listings include **Watch creator demo**, which opens the video the creator attached to that BOSS Tone Exchange liveset. **Attach audio** adds your own local recording to a listing; **Play sample** plays it inside the app. The **Recording** menu replaces or removes a copy, leaving the original audio untouched. Attached recordings are illustrative and are not verified audio of the creator's preset. **Source & download** takes you to BOSS Tone Exchange, where a Roland Account sign-in is required to download. Use the toolbar's **Import .tsl** after downloading. **Prepare for Tone Studio…** creates a named, byte-identical transfer copy and provides its file path, **Copy file path**, **Show file in Finder**, and **Open Tone Studio**. It explains the manual Librarian → Import → File step; it does not automatically import a file or write to the amp. **Export original .tsl** returns the exact imported file for BOSS Tone Studio. Reimporting the same download restores a missing managed file without creating a duplicate entry. Favorites and attached recordings persist across restarts.

The library is stored under the user's macOS Application Support directory in `KatanaWorkbench`. Attached audio is copied into its `Samples` folder and can be replaced. Creator demos open on YouTube; no audio is bundled, because no verified recordings of these presets are available locally. The curated listings are a static snapshot of BOSS Tone Exchange on 3 December 2026, selected by style and creator description; they have not been auditioned on this user's Katana. Third-party preset files are not bundled or redistributed. The app does not edit liveset parameters or transfer tones over USB. It performs a read-only CoreMIDI identity check to distinguish an amp that responds from an editor that cannot connect. BOSS Tone Studio must be able to connect before an exported tone can be loaded into one of the four saved amp slots.

## FS-6

On Katana-50 MkII FS-6 switch A selects Bank A/B and switch B selects CH1/CH2. To use both, connect a 1/4-inch stereo TRS cable from the FS-6 A+B jack to the amp's foot control jack; use a battery and latch mode. A mono cable from the FS-6 A jack gives one switch signal only. The functions are fixed by the amp, so this app does not offer button remapping.

## Current compatibility limit

On this Mac, BOSS Tone Studio currently reports “WRONG DEVICE” and USB audio capture has not produced guitar signal, even though the amp plays through its speaker. BOSS lists Katana-50 MkII macOS 27 hardware/driver and exclusive application compatibility as under testing. The library works independently of that connection; amp transfer is unverified.

Sources: [BOSS Tone Exchange MkII](https://bosstoneexchange.com/gear/katana_mk2/), [BOSS Tone Central MkII](https://bosstonecentral.com/liveset/category/katana_mk2/), [FS-6 support](https://support.roland.com/hc/en-us/articles/14473906969755-KATANA-50-MkII-Which-BOSS-foot-switches-can-I-use), [BOSS macOS compatibility](https://www.boss.info/global/support/support_news/25090811m1/).

The importer reads the MkII liveset structure documented by the MIT-licensed [ToneAI Katana project](https://github.com/cordfuse/toneai-katana-web/blob/main/nodejs/lib/patch/tsl.ts). Five downloaded MkII livesets (26 tones) were imported on this Mac on 3 December 2026; their stored bytes and parsed names were checked against the downloads. Other device families are rejected before parsing.


## Local downloaded presets and acceptance status

`local-presets/` is a private, Git-ignored project copy of nine downloaded files, with source paths and SHA-256 checksums in `manifest.json`. Downloads remain unchanged. `mk2/` contains High Gain Tones (8), Modern Metal (6), Orange Amps (8), BLACK METAL!! (3), and Growling riff (1). All five are imported into this Mac's Workbench library and persist in Application Support. These are local user data, not bundled defaults for other users.

`other-devices/` preserves Gojira, LTD EC-1000, and Metal Zone (all declare KATANA Gen3), plus Metal Collection 1 (declares GT). They are not MkII presets and were not imported or converted.

| Acceptance requirement | Verified state |
|---|---|
| Build and automated library tests | PASS, including rejection of Gen3 and GT files |
| Local compatible preset content | PASS: five livesets, 26 parsed tones, original bytes preserved |
| Search, favorites, library navigation | PASS from prior runtime checks; imported tone names also inspected |
| Preloaded in BOSS Tone Studio | BLOCKED: Import From opens; File icon and label do not open a chooser on this Mac |
| Load a preset into the amp and hear it | NOT VERIFIED; Workbench has no USB transfer implementation |
| Verified samples for individual tones | MISSING; current recordings attach to catalogue livesets, and no verified preset recordings are bundled |
| Broad fuzz/distortion library ready to play | PARTIAL: catalogue links exist; downloaded compatible content covers only five livesets and has not been auditioned |

The current app is a working local library, not a completed preset-to-amp worksuite. Next acceptance work should establish Tone Studio import/amp transfer, then audition the local tones and attach recordings to individual tones. Passing unit tests does not establish those user workflows.


## Setup UX pass — 3 December 2026

**Connect & test** is available from the sidebar and the persistent status bar. The app checks the amp once at startup; **Check amp** repeats a read-only MIDI identity request. The result is explicitly the last check, not a continuously monitored connection or proof of audible playback. The MIDI client is disposed after a reply or a three-second timeout. No patch or saved slot is changed.

| Step | Finding and resulting behavior | Acceptance |
|---|---|---|
| 1. Connect | Previously no connection feedback. Status now separates no port, no identity reply, and a recognized MkII model. | PASS on hardware: Katana-50 MkII responded |
| 2. Browse/import | Downloaded files remain first on All sounds; catalogue discovery stays separate. Search is cleared between pages to prevent an old query hiding tones. | Existing import/persistence checks retained; navigation inspected |
| 3. Choose tone | Previous tone rows looked actionable but were static. Rows are now buttons with selected state, a checkmark, and accessible tone names. | PASS: 5150 selected in High Gain Tones |
| 4. Prepare transfer | Previous paths exposed hash filenames. The selected tone and named transfer copy are passed as one sheet payload; this also fixes a stale sheet-state defect caught during this pass. | PASS: High Gain Tones.tsl revealed in Finder; SHA-256 matches download |
| 5. Connect editor | Both KATANA/KATANA and DAW CTRL/DAW CTRL pairs returned WRONG DEVICE. A separate CoreMIDI identity request returned the expected Roland MkII family and model code 05. | BLOCKED in Tone Studio; device identity works |
| 6. Audition/save | Setup offers Prepare 5150 test and explicit import/audition steps. It distinguishes auditioning from saving, with backup guidance before a slot overwrite. | NOT RUN: no tone transferred, no saved slot overwritten, no audible acceptance |

The installed editor identifies itself as version 2.1.0 build 47. This Mac runs macOS 27.2.1. BOSS lists both KATANA-50 MkII Hardware & Driver and Exclusive Application as Under Testing for macOS 27 in its [compatibility table](https://www.boss.info/global/support/support_news/25090811m1/) (checked 3 December 2026). This is relevant context, not a proven cause of the editor failure.

The live native screenshots and accessibility trees were inspected in the chat. A full keyboard/VoiceOver audit, smaller-window acceptance, audible preview, editor transfer and power-cycle persistence remain unverified. The original user screenshots document the mismatched-port error; subsequent matched-port attempts also failed. Do not claim the full preset-to-amp workflow is complete from build/test results.

Verification owner remains the Katana work session: resolve the editor/native MIDI bridge failure before the 5150 load/play/save acceptance. Repeating cable setup is not the current diagnostic next step because the amp already answers identity requests. Verified library and navigation checks should be reused unless their code changes. Candidate later work: per-tone recordings and local style/favorite metadata, rather than widening the curated catalogue before playback works.
