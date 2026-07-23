# Changelog

All notable changes to **Image Converter** are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project aims to follow [Semantic Versioning](https://semver.org/).

## [1.0.2] - 2026-07-22

### Added

- **WebP output** always available via bundled **libwebp** (macOS ImageIO cannot encode WebP)
- Lossy WebP with the existing Quality slider
- **Lossless WebP** toggle in Settings when format is WebP
- Transparency preserved for images with alpha (RGBA encode path)

### Changed

- WebP is no longer hidden from the format menu when ImageIO lacks WebP encode support

## [1.0.1] - 2026-07-22

### Added

- **JPEG chroma subsampling** control in Settings when output is JPEG:
  - **Automatic** — ImageIO chooses sampling (typically tied to quality)
  - **4:4:4** — full chroma (best color detail; larger files)
  - **4:2:2** — half horizontal chroma
  - **4:2:0** — half horizontal and vertical chroma (smallest; default)
- Explicit 4:4:4 / 4:2:2 / 4:2:0 use a built-in baseline JPEG encoder (ImageIO has no public subsample API)
- Help documents the new JPEG subsampling options

## [1.0.0] - 2026-07-22

### Added

- Initial release: native SwiftUI macOS app for batch image conversion
- Drag-and-drop queue for images and folders; **Add Files** picker
- Output formats: JPEG, PNG, HEIC, TIFF, WebP, GIF, BMP
- Reads common image types including JPEG, PNG, HEIC/HEIF, TIFF, WebP, GIF, BMP, and many RAW formats (via ImageIO)
- Quality slider for lossy formats (JPEG, HEIC, WebP)
- Optional resize: original size, fit longest edge, fixed width, or scale percent
- Strip metadata (EXIF / GPS) option
- Keep original base file names (change extension only)
- **New converted files stay next to the originals** (same folder, new extension)
- **Originals are moved** into a dated archive folder named like:

  ```text
  Converted on 2026-07-22 at 17-45-30
  ```

- Archive location: next to source files, Desktop, or a custom folder
- Toggle to disable archiving originals
- Queue list with dimensions, file size, and per-file status
- Progress for the batch; cancel in progress
- **Show Archive** opens the last originals folder in Finder
- Context menu: remove, show original / output in Finder
- Keyboard shortcuts: **⌘O** add files, **⌘↩** convert, **⌘.** cancel
- App icon and `build-app.sh` packaging (ad-hoc signed `.app`)
- In-app **Help** window (`Help.html`) with light/dark styling, Help menu, toolbar button, and **⇧⌘/**
