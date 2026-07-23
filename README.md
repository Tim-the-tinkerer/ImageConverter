# Image Converter

A native macOS app that batch-converts images, leaves the new files in place, and archives the old originals into a dated folder.

## Features

- **Batch convert** JPEG, PNG, HEIC, TIFF, WebP, GIF, BMP, and many RAW formats
- **Output formats:** JPEG, PNG, HEIC, TIFF, WebP (libwebp; lossy or lossless), GIF, BMP
- **New files stay next to the originals** (same folder, new extension)
- **Originals are moved** into a folder automatically named:

  ```text
  Converted on 2026-07-22 at 17-45-30
  ```

  Created next to your source files (default), on the Desktop, or in a folder you choose.
- **Quality control** for lossy formats
- **Optional resize** (longest edge, fixed width, or scale %)
- **Drag & drop** files or entire folders

## Requirements

- macOS 13 or later
- Xcode / Swift toolchain (to build)

## Build & run

```bash
cd ~/ImageConverter
./build-app.sh
```

Use `./build-app.sh --no-launch` to build without opening the app.

## Usage

1. Drop images (or folders) onto the window, or click **Add Files**
2. Pick an output format and optional resize/quality settings
3. Click **Convert** (⌘↩)
4. New images appear beside where the old ones were; originals land in **Converted on …** — use **Show Archive** to open that folder in Finder

## Help & changelog

- **In-app Help:** Help menu, toolbar **Help** button, or **⇧⌘/**
- Source: `Sources/ImageConverter/Resources/Help.html`
- **Changelog:** [CHANGELOG.md](CHANGELOG.md)

## Project layout

```text
ImageConverter/
├── Package.swift
├── AppInfo.plist
├── build-app.sh
├── CHANGELOG.md
├── Scripts/GenerateAppIcon.swift
└── Sources/ImageConverter/
    ├── ImageConverterApp.swift
    ├── ContentView.swift
    ├── ImageConverterHelp.swift
    ├── Resources/Help.html
    ├── Models/
    ├── Services/
    └── Views/
```
