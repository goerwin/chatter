# Branding assets

`Resources/ChatterIcon.svg` is the single source of truth for the app and README
icons. It shows speed lines flying into a speech bubble in the accent color.

## Regenerate

Requires Python 3, macOS `iconutil`, and `rsvg-convert` (`brew install librsvg`).

```sh
make assets
```

Generated files live in `Resources/Generated` and are checked in. Normal builds
and releases use these files without needing the SVG renderer installed.
After editing the source, regenerate and include the generated changes.

The generator produces:

- `Chatter.icns`, containing all ten required macOS icon sizes.
- A 256-pixel README icon.

Every icon size renders directly from the SVG. Intermediate PNG sizes are
created in a temporary directory and removed after packaging the ICNS.

`Scripts/build-app.sh` copies the ICNS into the app bundle, which macOS shows
in the Dock.
