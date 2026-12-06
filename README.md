# Katana Workbench

A native macOS preset library and direct USB/MIDI controller for Joakim's BOSS Katana-50 MkII. Tone Studio is no longer required to read the current tone, load a downloaded MkII preset, adjust basic controls, switch effects on/off, or restore the previous temporary tone.

## Screenshots — Preview v1.28-b40

Real disconnected state, nothing faked. Dark mode, 1440×900.

### 1. Slots & FS-6
![Slots & FS-6 — Restore backup, orange FS-6 toggles](docs/screenshots/01_slots.png)
`Restore backup` everywhere, orange FS-6 bank / channel toggles, one global disconnected state.

### 2. Connection
![Connection — Retry connection in orange](docs/screenshots/02_connection.png)
`Retry connection` is orange, everything else graphite. Amp not found = orange warning.

### 3. Favorites
![Favorites — orange hearts, orange Load on amp](docs/screenshots/03_favorites.png)
Hearts: outline grey → orange filled, never red. Red `KATANA` is brand only.

### 4. Discover
![Discover — downloaded vs not downloaded](docs/screenshots/04_discover.png)
Not downloaded = orange `Source & download`, Downloaded = graphite `Import pack` + check.

### 5. All tones
![All tones — orange Load, dismissible category banner](docs/screenshots/05_all_tones.png)
`Load` orange on focused card, orange hearts, category suggestions banner is dismissible.

### 6. Livesets
![Livesets — clean collections view](docs/screenshots/06_livesets.png)
Orange `Livesets` pill, grey outline hearts, clean collections list.

## Use

**Tuner (build 19).** The sidebar button opens a chromatic A440 tuner using the Katana USB dry guitar channels. It listens only while the popover is open, saves no audio and changes no amp settings. First use asks macOS for audio input access. On 5 December 2026, Joakim reported completing the live tuner test; the exact displayed note and cents were not recorded in this handoff.

**Brand icon (build 34).** The macOS icon uses Joakim's supplied transparent amp-and-katana logo at `assets/branding/katanaworkbench_logo.png`. The second supplied logo is retained as a source asset for a separately reviewed in-app brand treatment.

**Library and connection polish (build 20).** Hide a tone or liveset from its action menu after confirmation. Manage library restores hidden items; the source `.tsl` and Workbench's imported copy stay intact. Failed imports appear in a separate File errors list with the error, Retry and Hide/Show controls. Scanning `Tone_files` refreshes that list. Hidden items stay hidden across rescans and app restarts. Connection leads with status and a retry action; technical details are folded away. All tones reports the filtered count and uses wider cards. Slot cards distinguish a live unread slot from a local backup and show the backup timestamp. The tuner gives an offline path to Connection. Discover labels already imported and downloaded packs more clearly; Attach audio lives under More.

Connect USB and power on the amp. Open the app: it reads the current tone automatically and starts on **Livesets**. When disconnected, the library stays usable and amp actions are disabled until the amp answers. Every tone row has **Load on amp**: one click loads that tone, wherever the row is shown. Workbench backs up the current temporary tone, transfers the selected preset, and reads every transferred block back before reporting success. Start with MASTER low, then raise it comfortably while playing. In the library, arrow keys move a cursor, Return loads the tone under it and Space favorites it. These keys act only while the library is on screen and nothing is being typed or pressed. ⌘F jumps to search.

**Sidebar and loading (build 24).** The native sidebar toggle stays available on every screen. Its bottom modules show the tuner, Now playing, one connection-status line, and a compact saved-slot summary that expands after slots are read. Keep volume and Restore previous tone sit in the top toolbar; Restore appears only when a previous tone exists. Offline amp actions are disabled with a “Connect amp to enable” hint. During transfer the toolbar shows progress and status. Quiet load temporarily sets channel volume to zero, transfers and verifies the preset, then writes and verifies the intended volume. On failure Workbench attempts to restore and verify the previous tone. Quiet load has automated success-path coverage; its sound and pop behavior still needs a real-amp check.

**Quick amp controls and footswitch guide (build 25).** Amp controls are available as a compact sidebar popover from any page and as the full control panel on Connection. Both use the same live state; sliders write when released and effect toggles write immediately. The Slots & FS-6 page maps Switch A to Bank A/B and Switch B to CH1/CH2, then shows how those choices select the four saved channels. Both FS-6 switches must be set to FS-5L (LATCH); use the A+B output with a stereo TRS cable for both switches. A mono cable carries one switch only.

**Preset audit (build 33).** Connection includes local file checks for MkII structure, supported blocks, lengths and MIDI-safe bytes. It separates failed imports from valid converted drafts and groups identical transfer payloads. The optional Patch_1 check tests that block alone; it does not prove a full preset will load. The full-tone check tests each distinct converted draft as Workbench transfers it: channel volume is set to zero, every preset block is read back, and the original temporary tone and volume are restored and verified after each attempt. Failed file scans and current-version amp readback failures are excluded from All tones. The All tones banner offers a reversible bulk hide from the full library; hidden items can be restored in Manage library. The check never writes saved channels and does not audition sound quality. Results are versioned in the library index.

**Header and release label (build 34).** The app window title shows the product name first, followed by its version (for example, “KatanaWorkbench v1.29”). The bundle version and Git release tag identify the installed build.

**Discover in build 15.** Imported packs are hidden by default when their normalized filenames uniquely match a curated title. Matching .tsl files in Tone_files are marked ready to import. "Show packs in library" reveals owned listings. This filename matching does not prove source identity; imported livesets do not yet store their BOSS source IDs.

**Keys.** The library takes arrow keys when nothing is being typed and either the pointer rests on it or no control has focus. With the sidebar focused and the pointer elsewhere, the arrows keep navigating the sidebar. Return and Space also stay away from a focused button.

**Keep volume** is on by default in the amp options menu. The choice persists between launches. Each preset load reads the amp’s live temporary channel volume and uses it as the final value when enabled. Turning Keep volume off uses the preset’s channel volume. Restore always recovers the exact backup, including volume. The physical MASTER knob is unaffected. Gain, model and effect differences can still change perceived loudness; this is not loudness normalization. This applies to Workbench preset loads, not physical channel/footswitch changes or other editors. A standalone amp-model selector is not implemented yet.

On 5 December 2026, a native UI hardware test loaded 5150 (source channel volume 70) while the amp was at 51; readback verified 5150 at 51. Mid Heavy Metal was also observed loaded and verified at 51 with Keep volume enabled.

**Amp controls** offers gain, bass, middle, treble, presence, channel volume and on/off switches for Booster, MOD, FX, Delay and Reverb. The compact version is in a sidebar popover available on every page; the full version is on Connection. Slider changes are sent when editing ends; each change is read back. **Restore previous tone** restores the most recent pre-transfer snapshot, verifies it, and keeps an undo snapshot of the tone it replaced. The button names that tone and when the backup was made. Amp controls write only the temporary tone. A warning above the full controls says that each slider writes to the amp as soon as it is released.

**Livesets and All tones.** The Livesets tab browses imported files and collections; All tones searches individual tones across files, grouped by category. Category pills filter the compact list and optional grid; a source filter narrows results to one liveset. Each tone has a category control and an overflow menu for **Save to amp slot…** and **Hide tone from library…**. List subtitles avoid repeating source names; accessibility labels retain the source and filename. Removing a collection asks first. Suggestions use tone names and, for single-tone files, filenames. Uncategorized tones can be tagged manually. Rename sets without changing the original filename. Collections store ordered references to imported tones, and single-tone files are tucked under a collapsed section. **Discover** contains the curated BOSS Tone Exchange catalogue with Metal, Fuzz and Distortion filters. Discover hides listings whose titles match imported filenames (ignoring case and extra whitespace). **Import from Tone_files** scans the top level of `/Users/joakimthomter/Desktop/10_SYSTEMS/101_GUITAR/Tone_files`. **Import downloads** scans the top level of Downloads. Both actions validate the MkII device family and every tone’s transfer blocks, and copy compatible files into the managed library. The receipt lists added, duplicate and skipped files. **Choose .tsl files…** supports manual selection. Search includes imported filenames and tone names. Heart an individual tone in its liveset, then load it directly from Favorites. Favorites also keeps starred livesets and catalogue listings. Now playing is shown in the sidebar; its More actions menu opens connection details or checks the amp manually. After a verified Workbench load, an On amp badge identifies the exact tone in the library. Workbench reads the amp about every two seconds, updates the displayed tone after a hardware change, and retries automatically after a USB disconnect or wake. Check amp performs a manual read. Reading the amp can confirm the name without identifying the source file.

Ten catalogue listings offer external creator demos. Attach your own audio to a catalogue listing for local playback. These recordings are illustrative and not verified recordings of each preset. Source downloads require a Roland account; presets and creator audio are not redistributed in the app. Seven official Tone Central collection links are grouped in the BOSS Tone Central collections menu inside Discover. Original imported files export byte-for-byte intact. The optional **Prepare for Tone Studio…** action remains for workflows Workbench does not implement.

**Tone categories and tags (build 35).** Each tone has one primary category: Clean, Overdrive, Distortion, Fuzz, Delay, Reverb, Modulation, Synth, Octave or Uncategorized. Optional descriptive tags cover style and vibe, including Metal, Ambient, Doom, Shoegaze, Ethereal, Cinematic, Vintage and Experimental. Use the tag menu to add or remove them and the Tags filter to browse. Existing saved Metal and Ambient assignments remain readable as “review” groups; each tone's category menu offers an explicit suggested replacement and preserves the old label as a tag only when accepted. Other missing classifications can be accepted from the same menu or changed directly. Suggestions are based on tone names and, for single-tone files, filenames; they are suggestions only and are never sent to the amp. New fields in `library.json` are optional, so older library indexes still open. Discover retains its separate catalogue style filters.

**All tones tile polish (build 36).** Tone tiles give the main Load action a larger, compact speaker-icon button, use a narrow icon-only Tags filter, and show tone names with a slightly larger title style. Category, tag editing, and overflow actions remain separate.

**Locked title images (build 37).** The five title images Joakim locked on 6 December 2026 ship unchanged in the asset catalog at `Sources/KatanaWorkbench/Resources/Assets.xcassets`, as `TitleA_HorizontalRed`, `TitleB_StackedRed`, `TitleC_DarkRed`, `TitleD_WordmarkRed` and `TitleE_TaglineRed`. The home page heading shows the horizontal title in place of the “Livesets” and “All tones” text, and **About KatanaWorkbench** in the app menu opens a small About window with the wordmark and a grey version label. Both switch to `TitleC_DarkRed` in Dark mode, because it is the only set whose “Workbench” is white. The stacked and tagline sets are not shown yet. The images are never stretched or recoloured, and the build script copies the compiled catalog into the app.

**Colour rules (build 38).** The app follows the brand colour rules: red appears only on destructive controls; the brand orange `#FF6A00` (`Color.brandOrange`) marks primary, active and connected states — favourite hearts, the connected dot, the Connection sidebar icon and every button without an explicit tint; secondary surfaces use graphite and grey, and no blue-family tints remain in the sidebar or the amp controls. Category pill colours and the status colours in the audit and tuner views are unchanged.

**Category palette (build 39).** Tone category tints use the owner-approved rule-safe palette set on 6 December 2026: metal graphite `#58595B`, distortion pink `#FF2D55`, overdrive yellow `#FFCC00`, fuzz purple `#AF52DE`, clean green `#28CD41`, ambient grey `#8E8E93`, delay violet `#7D53C6`, reverb brown `#A2845E`, modulation lime `#A7C94F`, synth lavender `#C7A0F5`, octave rose `#FF9EBD`, uncategorized secondary. No red, orange or blue-family hues remain; a contract test pins every value.

**Review fixes (build 40).** The eight P0 findings from the v1.25 screenshot review: favourite hearts orange (shipped in build 38), "Restore backup" wording, orange primary buttons and links, the app accent moved to brand orange via an `AccentColor` asset so even system-rendered selection renders orange, a single non-duplicated About title with community disclaimer lines, the library header using the app icon plus system text instead of a tiny baked title, clearer Discover download states, and a dismissible category-suggestions banner. UI and copy only — no tone, amp or connection logic changed.

**Calm sidebar selection (build 41).** The selected sidebar row is a soft 14% brand-orange wash with orange text instead of the solid system accent pill, so the label stays readable. The rows are plain buttons now; the system no longer paints its own selection, which trades away sidebar arrow-key navigation.

**Saved channels (build 14).** The Katana-50 MkII keeps four channels. Workbench calls them Channel 1-A, 1-B, 2-A, 2-B (bank A or B, channel 1 or 2); the slot cards also show the amp's own BANK and CH buttons. **Slots & FS-6** reads the four names with **Read slots**, which changes nothing on the amp. **Save a tone here…**, or **Save to amp slot…** on any tone row, opens a sheet that shows the destination, the tone on the amp now and the replacement. Only its final **Overwrite** writes. The save runs in this order: confirm the amp is a Katana-50 MkII, read the whole channel, write that reading to `Backups/slot-<channel>-*.json`, write the tone, read the channel back. Success is reported only when every byte reads back the same. A failed step is reported with the backup path and is never retried on its own. The playing tone is not touched. **Keep volume does not apply:** the channel stores the preset's own channel volume, shown in the sheet, and nothing matches loudness between tones. Each slot card offers **Put back…** for the newest backup, through the same confirmation. Automated coverage uses a simulated amp; the app reported a real Channel 1-B save and readback on 5 December 2026. Joakim confirmed testing power-cycle retention; detailed readings are not recorded here. For footswitch selection, Switch A selects Bank A/B and Switch B selects CH1/CH2: A+CH1 is Channel 1-A, B+CH1 is Channel 1-B, A+CH2 is Channel 2-A, B+CH2 is Channel 2-B.

**Slot chooser (build 17).** Favorite tones appear first in a two-column grid, followed by other tones in a list. Search filters both groups. Choosing a tone only prepares the save; the final confirmation still controls the amp write.

**Category browsing (build 18).** The slot chooser uses the same categories as All tones. Selecting a category filters favorites and other tones together; search narrows the selected category further. All shows the full library again.

The slot addresses come from the official BOSS Tone Studio for KATANA MkII 2.1.0 (build 47) installed on this Mac, read as facts only. `config/address_map.js` lines 801–814 place `UserPatch(n)` at `0x10 00 00 00 + (n − 1) × 0x01 00 00` with the same block layout as Temporary. `businesslogic/ktn/model_info.js` lines 86–97 and 176 give model code `05` for the Katana-50 Mk II, with index 0 as PANEL and 1–4 as A:CH-1, A:CH-2, B:CH-1, B:CH-2. That puts the four channels at `10 01 00 00`, `10 02 00 00`, `10 03 00 00` and `10 04 00 00`. `patch_controller.js` lines 55–95 reads names straight from those addresses. `librarian_services.js` lines 49–66 reads the destination before writing, and `common/librarian.js` lines 66–103 writes each block to the slot address in pieces of at most 128 bytes. Workbench follows that librarian method. It does not use Tone Studio's editor WRITE command (`0x7F000104`), which goes through temporary memory.

Run `/Users/joakimthomter/Desktop/10_SYSTEMS/20_PROJECTS/tools/katana-workbench/script/build_and_run.sh --verify` to build, ad-hoc sign, verify and open the local debug app. For the standalone local Release app, run the same script with `--install`. It builds Release, ad-hoc signs and verifies it, archives an existing installed bundle to `/Applications/.HOMEDEV_BACKUPS/`, then installs and opens `/Applications/HOMEDEV/KatanaWorkbench.app`. Finder and Spotlight can launch that app directly. The installed app shares the existing Application Support library and backups. Release staging remains at `dist/release/KatanaWorkbench.app`; the bundle records the version from `Release.version`, build number and source Git revision. The app header shows the product name followed by the version. Bump version and build for every binary release. This local build is not notarized. Each new build is signed ad hoc, so macOS asks once for access to the Desktop folder the first time it opens (the app reads the conversion catalog there at launch, on the main thread). The window appears only after you click Allow. The canonical repository pushes to `https://github.com/joakimt90/katana-workbench.git`; the pushed release tag identifies the installed binary source revision.

## What actually works

| Capability | Evidence and limits |
|---|---|
| Read current amp tone | Native CoreMIDI identity and parameter requests on Katana-50 MkII |
| Load a downloaded tone without Tone Studio | 5150 transferred and read back; user confirmed hearing distorted guitar. Modern Downtuned also passed all transferred bytes |
| Backup before transfer | JSON snapshot written atomically and reread before the first tone write |
| Verified transfer and rollback | First experiment detected a Send/Return mismatch, restored Modern Brown, and verified the restoration. Automated tests exercise failed transfer and failed rollback paths |
| Restore from app UI | Modern Downtuned restored from 5150, then 5150 restored again, with readback each time |
| Live basic controls | Gain 48 → 49 → 48 verified via UI and amp readback |
| Effect switches | Booster on → off → on verified via UI and amp readback; all five switch states read from the amp |
| Repeated operations | Shared session survived load, repeated control changes, read and restore. Initial per-operation MIDI-client reopening failed and was replaced |
| Library preservation | Import, export, favorites and attached-audio regression tests pass |
| Read saved channel names | Sends the same 16-byte reads Tone Studio uses; verified on the real amp in build 13 (see row below) |
| Save a tone to a saved channel | Model check, bounds, backup before write, readback, no retry, offline and busy gates, cancel: tested against a simulated amp. The app reported Channel 1-B saved and read back on the real amp; Joakim confirmed power-cycle retention was tested, with no detailed log recorded here |
| Tests | 48 tests pass, including hidden-item persistence and failed-import retry |
| Read saved channel names on a real amp | Build 13 read Modern Brown, Classic Crunch, Full Clean and Lead Shred from the connected Katana-50 MkII on 5 December 2026, with the playing tone unchanged |
| Save-sheet cancel | Opened and cancelled on the real amp: slot names unchanged, no backup file, nothing sent |

Older 22-block and newer 31-block livesets were both exercised on hardware. The status block is read-only and excluded from transfer, matching the vendor's exclusion. The Katana-50 MkII has no Send/Return loop: its switch is explicitly set off during transfer; the imported source file is unchanged. No other parameter differences are ignored. Missing blocks in older files remain untouched, matching the bounded transfer footprint.

Other Katana models and generations are not supported for direct loading. The MIDI identity must match the Katana-50 MkII before a transfer. Unknown blocks, malformed values and incorrect block lengths are rejected before writing. Temporary writes go through `writeTemporary`, which refuses anything outside temporary tone memory. Saved-channel writes use a separate function, `writeSlot`, which accepts only the chosen channel's own address window and is reached only from the save sheet after confirmation. The UI's "verified on amp" means parameter readback, not an automated assessment of sound quality.

## Still missing from full Tone Studio parity

- Hardware acceptance of saved-channel saving: confirm the reported Channel 1-B save by switching channels and power cycling the amp; check that the channel keeps the tone.
- Capturing the edited amp tone back into an importable library liveset.
- Recording verified per-tone samples, USB recording setup and a sample comparison workflow.
- Style tags for imported tones and source-to-download matching. Current local favorites operate at liveset level.

These are not presented as working controls. Importing from a folder still reads only its top level, not subfolders; widening that would change which files reach the library and needs its own decision. Direct loading already removes the broken Tone Studio handoff from the main audition workflow.

## Ownership and data

`KatanaProtocol.swift` owns framing, checksums, address mapping, liveset validation and the explicit 50 MkII adaptation. `KatanaTransport.swift` owns CoreMIDI packet assembly and bounded read/write operations, including the separate saved-channel write. `AmpSlots.swift` owns the saved-channel mapping, backups and the fixed save order. `AmpSlotsView.swift` owns the Slots & FS-6 screen and the save sheet. `AmpConnection.swift` owns one serialized, shared session, UI state, backups, load/restore and readback verification. The app root owns this connection across windows. The existing LibraryStore remains the owner of imported files, favorites and sample mappings; no library schema migration was needed.

User data lives in `/Users/joakimthomter/Library/Application Support/KatanaWorkbench`. Imported originals use content hashes. `Backups/temporary-*.json` are recovery snapshots, kept across app restarts; `Backups/slot-<channel>-*.json` hold a saved channel as it was before Workbench overwrote it; `Transfers/` contains named copies for optional external handoff; `Samples/` contains copied recordings. Automatic deletion is not performed. A failed transfer attempts restore through the same transport; if that also fails, the error retains the backup path and does not claim recovery.

`local-presets/` is a private, Git-ignored project copy of nine downloads with source paths and checksums in `manifest.json`. Five MkII livesets were imported earlier: High Gain Tones (8 tones), Modern Metal (6), Orange Amps (8), BLACK METAL!! (3), Growling riff (1). The other copies declare Gen3 or GT and were not imported. Downloads remain untouched. The latest explicit Downloads import added Diverse Metal Tones (10 tones), bringing the managed library to six livesets / 36 tones. A later import from Tone_files and its `mkii-conversions` folder brought it to 57 livesets / 136 tones. Eight current downloads target Gen3, GT or WAZA-AIR and were skipped. Imports run only when requested; there is no background download sweep. Third-party files stay in the private user library rather than the Git repository.

## Hardware proof and sources

The disposable proof lives at `/tmp/katana-direct-proof/`; it is evidence and is not a runtime dependency. It established read, backup, temporary write and readback on the actual amp before integration. Its first failed normalization test and successful rollback are retained. The original pre-test Modern Brown snapshots are retained at:

- `/Users/joakimthomter/Library/Application Support/KatanaWorkbench/Backups/20261203-before-direct-5150.json`
- `/Users/joakimthomter/Library/Application Support/KatanaWorkbench/Backups/20261203-before-direct-5150-normalized.json`

Those experimental JSON arrays are evidence, not the production backup envelope consumed by Restore previous tone.

Protocol facts were cross-checked against the locally installed official BOSS Tone Studio 2.1.0 address map, librarian exclusions and identity handling. Workbench has no runtime dependency on that installation, and does not embed vendor JavaScript. Background references: [Katana developer protocol notes](https://github.com/katana-dev/docs), [ToneAI MkII format research](https://github.com/cordfuse/toneai-katana-web), [BOSS Tone Exchange](https://bosstoneexchange.com/gear/katana_mk2/).

Tone Studio still showed WRONG DEVICE on this macOS 27.2.1 machine, although CoreMIDI read/write worked. BOSS lists MkII driver/application compatibility with macOS 27 as [Under Testing](https://www.boss.info/global/support/support_news/25090811m1/). That editor failure is no longer a blocker for the direct functions above.

## FS-6

Katana-50 MkII uses FS-6 A for Bank A/B and B for CH1/CH2. Both switches require a stereo TRS cable from the FS-6 A+B jack, a battery and latch mode. Mono from A supplies one switch signal. The amp fixes these functions; Workbench does not offer remapping. [BOSS support](https://support.roland.com/hc/en-us/articles/14473906969755-KATANA-50-MkII-Which-BOSS-foot-switches-can-I-use).
