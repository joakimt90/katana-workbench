# Katana Workbench

A local macOS sound library for the BOSS Katana-50 MkII. It has 26 hand-selected BOSS Tone Exchange listings: 10 metal, 8 fuzz, and 8 distortion. Search by sound, style, creator, or descriptive keyword; save favorites; open the creator's source page; and import a downloaded `.tsl` liveset. Imported files stay byte-for-byte intact and can be exported again. Seven BOSS Tone Central collections remain available in the sidebar.

## Use

Run `./script/build_and_run.sh` from this project directory, or use the Codex Run action. Start with **Metal**, **Fuzz**, or **Distortion**. Ten listings include **Watch creator demo**, which opens the video the creator attached to that BOSS Tone Exchange liveset. **Attach audio** adds your own local recording to a listing; **Play sample** plays it inside the app. The **Recording** menu replaces or removes a copy, leaving the original audio untouched. Attached recordings are illustrative and are not verified audio of the creator's preset. **Source & download** takes you to BOSS Tone Exchange, where a Roland Account sign-in is required to download. Use the toolbar's **Import .tsl** after downloading. **Export original .tsl** returns the exact imported file for BOSS Tone Studio. Favorites and attached recordings persist across restarts.

The library is stored under the user's macOS Application Support directory in `KatanaWorkbench`. Attached audio is copied into its `Samples` folder and can be replaced. Creator demos open on YouTube; no audio is bundled, because no verified recordings of these presets are available locally. The curated listings are a static snapshot of BOSS Tone Exchange on 3 December 2026, selected by style and creator description; they have not been auditioned on this user's Katana. Third-party preset files are not bundled or redistributed. The app does not edit liveset parameters or communicate with the amp over USB. BOSS Tone Studio must be able to connect before an exported tone can be loaded into one of the four saved amp slots.

## FS-6

On Katana-50 MkII FS-6 switch A selects Bank A/B and switch B selects CH1/CH2. To use both, connect a 1/4-inch stereo TRS cable from the FS-6 A+B jack to the amp's foot control jack; use a battery and latch mode. A mono cable from the FS-6 A jack gives one switch signal only. The functions are fixed by the amp, so this app does not offer button remapping.

## Current compatibility limit

On this Mac, BOSS Tone Studio currently reports “WRONG DEVICE” and USB audio capture has not produced guitar signal, even though the amp plays through its speaker. BOSS lists Katana-50 MkII macOS 27 hardware/driver and exclusive application compatibility as under testing. The library works independently of that connection; amp transfer is unverified.

Sources: [BOSS Tone Exchange MkII](https://bosstoneexchange.com/gear/katana_mk2/), [BOSS Tone Central MkII](https://bosstonecentral.com/liveset/category/katana_mk2/), [FS-6 support](https://support.roland.com/hc/en-us/articles/14473906969755-KATANA-50-MkII-Which-BOSS-foot-switches-can-I-use), [BOSS macOS compatibility](https://www.boss.info/global/support/support_news/25090811m1/).

The importer reads the MkII liveset structure documented by the MIT-licensed [ToneAI Katana project](https://github.com/cordfuse/toneai-katana-web/blob/main/nodejs/lib/patch/tsl.ts). A real user-exported liveset has not yet been available for acceptance testing on this Mac.
