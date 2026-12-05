# Katana Workbench

A native macOS preset library and direct USB/MIDI controller for Joakim's BOSS Katana-50 MkII. Tone Studio is no longer required to read the current tone, load a downloaded MkII preset, adjust basic controls, switch effects on/off, or restore the previous temporary tone.

## Use

Connect USB and power on the amp. Open the app: it reads the current tone automatically. When disconnected, the library stays usable, the Now playing bar names the cause and the next step, and Load buttons stay off until the amp answers. Under **Livesets**, select a liveset and a tone, then **Load selected on amp**. Workbench backs up the current temporary tone, transfers the selected preset, and reads every transferred block back before reporting success. Start with MASTER low, then raise it comfortably while playing.

**Keep volume** is on by default in the persistent Now playing bar. The choice persists between launches. Each preset load reads the amp’s live temporary channel volume and substitutes only that byte before transfer, so the preset’s volume is never written first. Full transfer readback and backup/rollback still apply. Turning Keep volume off uses the preset’s channel volume. Restore always recovers the exact backup, including volume. The physical MASTER knob is unaffected. Gain, model and effect differences can still change perceived loudness; this is not loudness normalization. This applies to Workbench preset loads, not physical channel/footswitch changes or other editors. A standalone amp-model selector is not implemented yet.

On 5 December 2026, a native UI hardware test loaded 5150 (source channel volume 70) while the amp was at 51; readback verified 5150 at 51. Mid Heavy Metal was also observed loaded and verified at 51 with Keep volume enabled.

**Amp controls** offers gain, bass, middle, treble, presence, channel volume and on/off switches for Booster, MOD, FX, Delay and Reverb. Slider changes are sent when editing ends; each change is read back. **Restore previous tone** restores the most recent pre-transfer snapshot, verifies it, and keeps an undo snapshot of the tone it replaced. The button names that tone and when the backup was made. Saved channel memory is not written.

**Livesets** is the imported library. Use **All tones** to search and load individual tones across every file, grouped by category. Category pills filter both the compact list and the optional grid. The tag menu changes a tone’s category. Suggestions use tone names and, for single-tone files, filenames. Uncategorized tones can be tagged manually. Rename sets without changing the original filename. Collections store ordered references to imported tones, and single-tone files are tucked under a collapsed section. **Discover** contains the curated BOSS Tone Exchange catalogue with Metal, Fuzz and Distortion filters. Discover hides listings whose titles match imported filenames (ignoring case and extra whitespace). **Import from Tone_files** scans the top level of `/Users/joakimthomter/Desktop/10_SYSTEMS/101_GUITAR/Tone_files`. **Import downloads** scans the top level of Downloads. Both actions validate the MkII device family and every tone’s transfer blocks, and copy compatible files into the managed library. The receipt lists added, duplicate and skipped files. **Choose .tsl files…** supports manual selection. Search includes imported filenames and tone names. Heart an individual tone in its liveset, then load it directly from Favorites. Favorites also keeps starred livesets and catalogue listings. The Now playing bar shows the last verified tone, the connection cause and next step, the result of the last load, Keep volume, and Restore previous tone. Its menu opens connection details or checks the amp manually. After a verified Workbench load, an On amp badge identifies the exact tone in the library. Workbench reads the amp about every two seconds, updates the displayed tone after a hardware change, and retries automatically after a USB disconnect or wake. Check amp performs a manual read. Reading the amp can confirm the name without identifying the source file.

Ten catalogue listings offer external creator demos. Attach your own audio to a catalogue listing for local playback. These recordings are illustrative and not verified recordings of each preset. Source downloads require a Roland account; presets and creator audio are not redistributed in the app. Seven official Tone Central collection links are grouped in the BOSS Tone Central collections menu inside Discover. Original imported files export byte-for-byte intact. The optional **Prepare for Tone Studio…** action remains for workflows Workbench does not implement.

**Origin and categories (build 12).** Recovered files and converted drafts carry a gray badge: Recovered, or Draft · Gen 3, GT or WAZA-AIR. The badge comes from `conversion-details.json` in the Tone_files `mkii-conversions` folder, matched by content hash, and its tooltip lists what changed for that tone. Originals carry no badge. The fields are written to `library.json` only for matched files; an older index still opens, and an older build ignores the new keys. Lists show originals first, then recovered, then drafts, A to Z inside each group. Categories are Metal, Distortion, Fuzz, Clean, Ambient (stored as `Reverb & Delay`), Octave (stored as `Octave & Pitch`) and Uncategorized, with one color per category in the library and in Discover. **Metal** is a new stored value. Existing saved categories were not changed, so re-tag metal tones that are still saved as Distortion. Add categories only and never rename a stored value: the index decodes strictly, and a rename makes the library unreadable.

Run `/Users/joakimthomter/Desktop/10_SYSTEMS/20_PROJECTS/tools/katana-workbench/script/build_and_run.sh --verify` to build, ad-hoc sign, verify and open the local debug app. For the standalone local Release app, run the same script with `--install`. It builds Release, ad-hoc signs and verifies it, archives an existing installed bundle to `/Applications/.HOMEDEV_BACKUPS/`, then installs and opens `/Applications/HOMEDEV/KatanaWorkbench.app`. Finder and Spotlight can launch that app directly. The installed app shares the existing Application Support library and backups. Release staging remains at `dist/release/KatanaWorkbench.app`; the bundle records the version from `Release.version` in `KatanaWorkbenchApp.swift` (1.01 in build 12), the build number and its source Git revision. The window title bar shows that version as a red ticker (v 1.01). Bump the last two digits for every shipped work session (1.01 → 1.02) and the build number with it. This local build is not notarized. No Git remote is configured, so delivery commits and release tags remain local until a remote is added.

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
| Tests | 23 tests pass, including origin catalog, category titles, release ticker, failure-cause wording, restore summaries, volume preservation at 0/37/100, disabled behavior, invalid snapshots, persisted preferences, batch import and rollback |

Older 22-block and newer 31-block livesets were both exercised on hardware. The status block is read-only and excluded from transfer, matching the vendor's exclusion. The Katana-50 MkII has no Send/Return loop: its switch is explicitly set off during transfer; the imported source file is unchanged. No other parameter differences are ignored. Missing blocks in older files remain untouched, matching the bounded transfer footprint.

Other Katana models and generations are not supported for direct loading. The MIDI identity must match the Katana-50 MkII before a transfer. Unknown blocks, malformed values and incorrect block lengths are rejected before writing. All production writes are constrained to temporary tone memory. The UI's “verified on amp” means parameter readback, not an automated assessment of sound quality.

## Still missing from full Tone Studio parity

- Writing the four saved amp channels, saved-slot backup/restore and power-cycle acceptance.
- Selecting amp models and detailed effect algorithms/parameters, effect chains and global settings.
- Capturing the edited amp tone back into an importable library liveset.
- Recording verified per-tone samples, USB recording setup and a sample comparison workflow.
- Style tags for imported tones and source-to-download matching. Current local favorites operate at liveset level.

These are not presented as working controls. The next hardware milestone is backed-up, explicit saved-slot writing and readback, then a power-cycle test. Direct loading already removes the broken Tone Studio handoff from the main audition workflow.

## Ownership and data

`KatanaProtocol.swift` owns framing, checksums, address mapping, liveset validation and the explicit 50 MkII adaptation. `KatanaTransport.swift` owns CoreMIDI packet assembly and bounded read/write operations. `AmpConnection.swift` owns one serialized, shared session, UI state, backups, load/restore and readback verification. The app root owns this connection across windows. The existing LibraryStore remains the owner of imported files, favorites and sample mappings; no library schema migration was needed.

User data lives in `/Users/joakimthomter/Library/Application Support/KatanaWorkbench`. Imported originals use content hashes. `Backups/temporary-*.json` are recovery snapshots, kept across app restarts; `Transfers/` contains named copies for optional external handoff; `Samples/` contains copied recordings. Automatic deletion is not performed. A failed transfer attempts restore through the same transport; if that also fails, the error retains the backup path and does not claim recovery.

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
