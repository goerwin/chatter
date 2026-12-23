# Branding assets

`Resources/ChatterIcon.svg` is the single source of truth for the app and README
icons. It shows speed lines flying into a speech bubble in the accent color.

After editing it, run `make icons` and commit the generated files. It needs only
Xcode, and uses the shared icon script in
[dotfiles](https://github.com/goerwin/dotfiles#app-icons). It writes to
`Resources/Generated`:

- `Chatter.icns`, with all ten macOS icon sizes. `Scripts/build-app.sh` copies it
  into the app, and macOS shows it in the Dock.
- `readme-icon.png`, a 256-pixel icon for the README.
