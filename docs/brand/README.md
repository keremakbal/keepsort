# keepsort brand assets
Source of truth is the SVG set in `keepsort-logo/`. All shapes are paths; the wordmark is Inter SemiBold converted to outlines (SIL Open Font License), so no font is needed to render it.

| File | Use |
|------|-----|
| `keepsort-mark.svg`, `-mark-dark.svg` | Full mark on light (teal, amber) and dark (mint, amber) |
| `keepsort-mark-small.svg`, `-mark-small-dark.svg` | Simplified mark for 16 px and 24 px: no label lines, no amber |
| `keepsort-mark-black.svg`, `-mark-white.svg` | One-color marks (print, stamps, overlays) |
| `keepsort-lockup*.svg` | Mark plus wordmark: default, dark, black, white |
| `keepsort-app-icon.svg`, `-app-icon-small.svg` | App icon source, full and small-size master |
| `keepsort-preview-sheet.svg` | Review sheet of all sizes (labels are live text; not a logo asset) |

## Palette (read from the SVGs)
| Name | Hex | Role | Use |
|------|-----|------|-----|
| Keep Teal | `#0F766E` | Primary mark, app icon background | On light |
| Mint | `#5EEAD4` | Primary mark | On dark |
| Amber | `#F2A93B` | Accent: the upper label line | Light and dark |
| Ink | `#1D2433` | Wordmark on light, dark background | Light text, dark surface |
| Paper | `#F7F7F5` | Light background, glyph on the teal icon | Light surface |

## Rules
- Amber only fills an area that teal (or mint) already defines. Never use it as a stand-alone shape, text color or background.
- Use the small mark below 32 px. Do not recolor, stretch or add effects.

## Dark mode (app)
The app follows the system appearance; Settings has Appearance: System, Light, Dark. All UI colors come from system styles or the asset catalog, never hard-coded values.
- `AccentColor`: Keep Teal `#0F766E` in light, Mint `#5EEAD4` in dark (text, icons, selection, focus). Teal is 3.05:1 on the dark window and fails there, which is why dark uses Mint (11.3:1 on `#1E1E1E`, 5.47:1 for teal on white).
- `ButtonFill`: Keep Teal `#0F766E` in both appearances, for filled (prominent) buttons with a white label (5.47:1). White on Mint is 1.48:1 and fails, so the accent is not used as a button fill. The fill is 3.05:1 against the dark window and 4.63:1 against the light window.
- `AppearanceTests` checks these ratios from the built asset catalog.
