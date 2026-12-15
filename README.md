# Pillbar

A good-looking replacement taskbar for locked-down Windows PCs. **No admin rights, no install.**
Built for school computers where the real taskbar is blank, hidden or missing.

- Shows every open window as a button. Click to switch, click again to minimise, right-click to close.
- Pinned shortcuts, an app menu, a "Run" box and a clock.
- Reserves its own strip of screen, so maximised windows stop above it.
- Dark glassy look with an accent colour you choose.
- Everything is set in one file, `config.json`.

## Use it

1. Download the ZIP from GitHub (green **Code** button -> **Download ZIP**) and extract it somewhere you can write to, like Documents or a USB stick.
2. Double-click **`Pillbar.vbs`** (or `Start.bat`). That's the one command: it starts the bar with no console window.

If it doesn't appear, double-click **`Debug.bat`** instead. It shows the error.
If Windows blocked the files, right-click the ZIP before extracting -> Properties -> **Unblock**.

To start it automatically at login, run `wscript Pillbar.vbs /startup` once (Win+R). It adds a shortcut to your Startup folder; no admin rights needed. Delete `Pillbar.lnk` from `shell:startup` to undo.

## Customise (`config.json`)

| Setting | What it does |
|---|---|
| `position` | `"bottom"` or `"top"` |
| `height` | Bar height in pixels (default 52) |
| `accent` | Highlight colour, e.g. `"#7C5CFF"` |
| `clock24h` | `true` for 24-hour time |
| `pinned` | Buttons on the bar |
| `menu` | Items in the start menu |

Each item is `{ "name": "...", "icon": "", "run": "program, folder or link", "args": "optional" }`.
Icons use the Windows *Segoe MDL2 Assets* font ([glyph list](https://learn.microsoft.com/windows/apps/design/style/segoe-ui-symbol-font)); an emoji also works.

## Limits

- It floats on the desktop as its own bar. It can't replace Explorer's real taskbar, since that needs admin.
- It needs PowerShell in normal (Full Language) mode. Some schools lock PowerShell down; if so you'll see the reason in `pillbar-error.log`.
- Primary monitor only.
- Windows 10 / 11.

MIT licensed.
