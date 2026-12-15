# Pillbar

A good-looking replacement taskbar for locked-down Windows PCs. **No admin rights, no install.**
Built for school computers where the real taskbar is blank, hidden or missing.

- Shows every open window as a button. Click to switch, click again to minimise, right-click to close.
- Pinned shortcuts, an app menu, a "Run" box and a clock.
- Reserves its own strip of screen, so maximised windows stop above it.
- Dark glassy look with an accent colour you choose.
- Everything is set in one file, `config.json`.

## Use it

Pick **one** launcher. Each is the whole program in a single file: the first time it runs it unpacks itself to `%LOCALAPPDATA%\Pillbar` and starts the bar.

| File | Use it when |
|---|---|
| [`Pillbar.bat`](Pillbar.bat) | **Recommended.** Works on any Windows PC that has PowerShell. |
| [`Pillbar.vbs`](Pillbar.vbs) | Starts with no flash of a window. Needs VBScript, which newer Windows 11 versions no longer include. If Windows asks *"Choose an app to open .vbs files"*, use `Pillbar.bat` instead. |

### Easiest: copy and paste (never gets blocked)

Windows (Smart App Control / SmartScreen) blocks script files that come from the internet. A file you make yourself isn't blocked, so:

1. Open [`Pillbar.bat`](Pillbar.bat) here on GitHub and click **Copy raw file** (the clipboard icon above the code).
2. Open **Notepad**, paste, then **File -> Save as**. Name it `Pillbar.bat`, set **Save as type** to **All files**, and save it to your Desktop or Documents.
3. Double-click it. A small window shows for a few seconds, then the bar appears.

### Or download it

Download `Pillbar.bat` (or the release ZIP), then **unblock it before running**:

1. Right-click the file (or the ZIP, *before* extracting) and choose **Properties**.
2. On the **General** tab, tick **Unblock** (near the bottom), then click **OK**.
3. Double-click it.

Or, in PowerShell inside the folder: `Get-ChildItem -Recurse | Unblock-File`

> **Only run `Pillbar.bat` or `Pillbar.vbs`.** The other files in the repo (`Start.bat`, `Debug.bat`, `Pillbar.ps1`) are for reading and editing the code. If you download them they are blocked as well, and double-clicking `Start.bat` is what shows the *"Smart App Control blocked a file that may be unsafe"* message.

### If it doesn't work

- **"Smart App Control blocked a file that may be unsafe" / "Windows protected your PC":** the file still has the internet mark. Use the copy-and-paste method above; a file you save yourself isn't marked.
- **"Choose an app to open .vbs files":** this PC has no VBScript. Use `Pillbar.bat`.
- **Nothing happens:** run `Pillbar.bat /debug` to see the error.
- **A message says PowerShell is in a restricted mode:** your PC locks PowerShell down, and Pillbar can't run there.
- **Smart App Control is on:** it can block scripts even after unblocking. Smart App Control only exists on some fresh Windows 11 installs. You can check under *Windows Security -> App & browser control -> Smart App Control*; turning it off needs admin rights and can't be undone without reinstalling Windows, so don't do this on a school PC.

### Options

Add one of these after the file name (for example in a Command Prompt, or `wscript Pillbar.vbs /startup` for the VBS):

| Option | What it does |
|---|---|
| *(none)* | Start the bar |
| `/startup` | Start it and also start it at every login (no admin needed; delete `Pillbar.lnk` from `shell:startup` to undo) |
| `/config` | Open `config.json` in Notepad |
| `/debug` | Start it in a visible window that shows errors |

The loose files are the same program unpacked. After editing `Pillbar.ps1` or `config.json`, rebuild both launchers with `python3 tools/make_launchers.py`.

## Customise (`config.json`)

Run `Pillbar.bat /config` to open it, edit, save, then quit and restart the bar.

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
