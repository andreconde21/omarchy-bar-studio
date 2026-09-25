# Bar Studio

Omarchy bar widget for arranging the bar itself — move widgets between left, center and right, reorder them, and switch between saved layout profiles, without hand-editing `shell.json`.

![Preview](preview.png)

## What it does

- Lists every widget in the `left`, `center` and `right` sections in their real order
- Select a widget, then move it to another section or one slot earlier/later
- Removes a widget from the bar, or adds any installed bar widget from a searchable list
- Shows existing tray-hosted widgets; collapse and release controls appear only when the bar host exposes the full shell configuration API
- Sets the bar position (top/bottom/left/right), transparency, and the center anchor
- Saves the whole bar as a named profile and applies it later — useful for "Work", "Presenting", "Minimal"

Layout and profile edits use the bar's mutation API. Adding and removing widgets use the supported `omarchy` CLI. The installed widget list comes from `omarchy-plugin-catalog`.

## Requirements

- Omarchy 4 / Quickshell plugin support
- For the collapse feature: a bar host that exposes the full shell configuration API, plus a tray widget that reads a `hosted` array from its own layout entry. Omarchy 4.0.4 gives third-party bars a scoped API, so collapse and release are unavailable there.
  **The stock `omarchy.tray` does not** — it honours only `pinned` and `hidden`. With the stock tray,
  collapsing hides the widget from the bar and keeps it enabled, but it will not appear inside the
  drawer; use Bar Studio's own "Collapsed in tray" list to put it back.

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

- Where the full configuration API is available, "Collapse into tray drawer" removes the widget from the visible layout, keeps it enabled through a top-level `plugins[]` entry, and adds it to the tray entry's `hosted` array. Whether it then *appears* in the drawer depends on the tray implementation reading that array — the stock tray does not (see Requirements).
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
