# Pillbar

A good-looking replacement taskbar for locked-down Windows PCs. **No admin rights, no install.**
Built for school computers where the real taskbar is blank, hidden or missing.

- Looks like the Windows 11 taskbar: centred icons, Start, a Search box, Task View, and the tray with language, Wi-Fi, volume and clock.
- Every open window is an icon. Click to switch, click again to minimise, right-click to close. Your real pinned apps are copied over.
- Start menu with a grid of apps and a search / run box.
- Follows your Windows light or dark theme. Optional weather widget.
- Reserves its own strip of screen, so maximised windows stop above it.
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
| `/restore` | Show the normal Windows taskbar again |

The loose files are the same program unpacked. After editing `Pillbar.ps1` or `config.json`, rebuild both launchers with `python3 tools/make_launchers.py`.

## How it behaves

| Do this | What happens |
|---|---|
| Click an app icon | Opens it, or switches to it. Click the active app again to minimise it. With several windows, each click cycles through them |
| Right-click an app icon | Open new window, Pin to / Unpin from taskbar, Close window (or Close all windows) |
| Middle-click an app icon | Opens a new window of that app |
| Click **Start** / **Search** | Opens the real Windows Start menu / Search (same as pressing Win / Win+S) |
| Right-click **Start** | The Windows power-user menu (Win+X) |
| Click **Task View** | Task View (Win+Tab) |
| Click Wi-Fi or volume | Quick settings (Win+A). Click the clock for the calendar and notifications (Win+N). Click the language for the input switcher |
| Click the weather widget | The Windows Widgets panel (Win+W) |
| Right-click an empty part of the bar | Task Manager, Taskbar settings, Show the desktop, Quit Pillbar |
| Click the thin strip at the far right | Show the desktop |

Pinning and unpinning is saved in `pins.json` next to the program, so it survives restarts.

## What can't be copied

Pillbar is an ordinary program, not the Windows shell, so a few things of the real taskbar are out of reach without admin rights:
- the real system tray (the icons behind the `^` button, battery and notification badges),
- window preview thumbnails when you hover, jump lists, and orange "flashing" for apps that want attention,
- apps that only exist as Store/UWP shortcuts can't be imported from your real taskbar pins (open ones still appear).

## Customise (`config.json`)

Run `Pillbar.bat /config` to open it, edit, save, then quit and restart the bar.

| Setting | What it does |
|---|---|
| `position` | `"bottom"` (default) or `"top"` |
| `align` | `"center"` (Windows 11 style, default) or `"left"` |
| `theme` | `"auto"` follows Windows light/dark (default), or `"light"` / `"dark"` |
| `coverTaskbar` | `true` puts the bar at the very bottom of the screen, over any existing taskbar |
| `useWindowsMenus` | `true` (default): Start, Search, Wi-Fi/volume, clock and Task View open the **real** Windows flyouts. `false` uses Pillbar's own start menu and the Settings pages |
| `hideWindowsTaskbar` | `true` (default) hides the real Windows taskbar while Pillbar runs, so Pillbar really is at the bottom. It comes back when you quit Pillbar, even if Pillbar is closed in a hurry. If it is ever stuck hidden, run `Pillbar.bat /restore` |
| `language` | `"auto"` (default) shows Hebrew text when Windows is set to Hebrew and English otherwise. Use `"he"` or `"en"` to force one |
| `mirror` | `"auto"` (default) puts the tray on the left on right-to-left languages (Hebrew, Arabic), because that is where Windows opens its own quick-settings and calendar flyouts. Use `true` or `false` to force it |
| `acrylic` | `true` gives the frosted-glass look of the real taskbar but is slow on PCs without a graphics card; `false` (default) uses a plain solid bar |
| `importPinned` | `true` copies the apps pinned on your Windows taskbar. If none are found, `pinned` is used |
| `weather` | A city name, like `"London"`, shows a weather widget on the left. Empty hides it. It looks up the city on open-meteo.com every 30 minutes and sends nothing else |
| `accent` | Optional highlight colour, e.g. `"#7C5CFF"` |
| `clock24h` | `true` for 24-hour time; leave out to follow Windows |
| `pinned` | Buttons on the bar if nothing is imported |
| `menu` | Tiles in the start menu |

Each item is `{ "name": "...", "icon": "\uE838", "run": "program, folder or link", "args": "optional" }`.
`icon` is only used when the app has no icon of its own. It uses the Windows *Segoe Fluent Icons* font.

## Limits

- It floats on the desktop as its own bar. It can't replace Explorer's real taskbar, since that needs admin.
- It needs PowerShell in normal (Full Language) mode. Some schools lock PowerShell down; if so you'll see the reason in `pillbar-error.log`.
- Primary monitor only.
- Windows 10 / 11.

MIT licensed.
