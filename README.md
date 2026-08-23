# Bar Studio

Omarchy bar widget for arranging the bar itself — move widgets between left, center and right, reorder them, collapse them into the tray drawer, and switch between saved layout profiles, without hand-editing `shell.json`.

![Preview](preview.png)

## What it does

- Lists every widget in the `left`, `center` and `right` sections in their real order
- Select a widget, then move it to another section or one slot earlier/later
- Removes a widget from the bar, or adds any installed bar widget from a searchable list
- Collapses a widget into the tray drawer so it stays reachable but off the bar, and releases it again
- Sets the bar position (top/bottom/left/right), transparency, and the center anchor
- Saves the whole bar as a named profile and applies it later — useful for "Work", "Presenting", "Minimal"

Edits go through the same helpers the bar's own drag gestures use, so a change made here and a change made by dragging a widget produce the same `shell.json` write.

## Requirements

- Omarchy 4 / Quickshell plugin support
- A tray widget on the bar (`omarchy.tray` or a clone) if you want the collapse feature

## Configuration

Layout profiles are stored on the widget's own entry:

```json
{
  "id": "andreconde.bar-studio",
  "profilesJson": "[]"
}
```

Profiles capture every section, the bar position, transparency and the center anchor. There is nothing to configure by hand — the panel writes this for you.

## Notes

- "Collapse into tray drawer" removes the widget from the visible layout, keeps it enabled through a top-level `plugins[]` entry, and lists it in the tray's `hosted` array. That is the tray's own contract, so the widget keeps working inside the drawer.
- Removing a widget disables it. Adding it back from the searchable list re-enables it in the section you pick.

## Install

```bash
omarchy plugin add https://github.com/andreconde21/omarchy-bar-studio.git --enable --yes
```

## Remove

```bash
omarchy plugin remove andreconde.bar-studio --yes
```

Removing the plugin leaves your bar exactly as it is — it only takes away the editor. Layout profiles live on the widget's own entry in `shell.json` and go with it.

## License

MIT — see [LICENSE](LICENSE).
