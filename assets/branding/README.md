# Katana Workbench brand assets

Both PNGs were supplied by Joakim on 6 December 2026 and moved from `/Users/joakimthomter/Downloads/` into this folder.

- `katanaworkbench_logo.png` — approved macOS application icon source; transparent outer pixels are preserved.
- `katanaworkbench_logo2.png` — in-app brand art source for a restrained sidebar treatment, pending the UI proposal gate.

The build script generates the macOS ICNS from the icon source. Keep both source PNGs unchanged.

## Locked title images

The five locked title images were supplied on 6 December 2026 and are stored unchanged in the app's asset catalog, `Sources/KatanaWorkbench/Resources/Assets.xcassets`, one image set per file: `TitleA_HorizontalRed`, `TitleB_StackedRed`, `TitleC_DarkRed`, `TitleD_WordmarkRed` and `TitleE_TaglineRed`. `TitleD_WordmarkRed` is the locked master.

Never stretch, flip, recolour, shadow or regenerate them. The app shows them only through `TitleImage` in `Sources/KatanaWorkbench/TitleAssets.swift`, which fits each image to its frame. Only `TitleC_DarkRed` has a white “Workbench”, so Dark mode uses it in place of the black-text sets.
