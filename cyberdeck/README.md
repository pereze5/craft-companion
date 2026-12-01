# Cyberdeck setup

## Start Craft Companion automatically, full-screen

On the Pi, after building or installing the app:

```bash
bash cyberdeck/install-autostart.sh
```

This adds:
- an autostart entry, so the app opens full-screen every time the Pi logs in
- a desktop launcher that opens without the "Execute?" question

If the script can't find the app, give it the path:

```bash
bash cyberdeck/install-autostart.sh ~/craft-companion/src-tauri/target/release/tauri-sveltekit-sqlite
```

Undo with `bash cyberdeck/install-autostart.sh --remove`.

## Full-screen behaviour

- On a small screen (600 px tall or less, like the 800×480 cyberdeck display) the app starts full-screen by itself.
- On a laptop it starts in a normal window.
- `--fullscreen` / `--windowed` on the command line override this.
- **F11** switches full-screen on and off.
