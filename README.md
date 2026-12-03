# Application Installer

![License: GPL-3.0-only](https://img.shields.io/badge/License-GPL--3.0--only-blue.svg)
![Version](https://img.shields.io/badge/Version-2.3.5g-2DD4BF.svg)
![Platform: Windows](https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows&logoColor=white)
![PowerShell 5.1](https://img.shields.io/badge/PowerShell-5.1-5391FE?logo=powershell&logoColor=white)
![Open Source](https://img.shields.io/badge/Open%20Source-brightgreen.svg)

A portable Windows software launcher for PC repair shops and anyone who sets up the same programs again and again. You prepare a kit once: installers, a checklist and an optional wallpaper. You put it on an ISO, mount the disc on a freshly installed PC and tick the apps you want. The launcher runs them for you, one after another or all together.

It is two PowerShell scripts and two CMD files. There is nothing to install and nothing to build. The launcher works from the drive it starts from, so the kit keeps working when Windows gives the mounted disc a different drive letter.

[فارسی](README.fa.md) · [Releases](https://github.com/moein8668-git/Application-Installer/releases) · [Report an issue](https://github.com/moein8668-git/Application-Installer/issues)

![Application Installer in use](images/demo.gif)

[Watch the full walkthrough with narration (1:40)](images/intro.mp4)

![Application Installer with the sample package list](images/launcher-preview.png)

## Contents

- [Why it exists](#why-it-exists)
- [Features](#features)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Project layout](#project-layout)
- [Prepare the master folder](#prepare-the-master-folder)
- [Use it on a customer PC](#use-it-on-a-customer-pc)
- [Supported task types](#supported-task-types)
- [Silent switches and detection](#silent-switches-and-detection)
- [Install order, presets and auto-start](#install-order-presets-and-auto-start)
- [Config Editor](#config-editor)
- [Configuration reference](#configuration-reference)
- [Customize the kit](#customize-the-kit)
- [Logs and troubleshooting](#logs-and-troubleshooting)
- [Contributing](#contributing)
- [Disclaimer and project status](#disclaimer-and-project-status)
- [License](#license)

## Why it exists

When you set up PCs for customers, you probably know your installers folder by heart: 7-Zip first, then a media player, then whatever else this customer asked for. The existing all-in-one tools I found build one big file, and changing even one app is painful.

Here the installers stay separate files. If VLC needs an update, you drop the new installer into the folder, point the editor at it and keep the rest of your list.

## Features

### The launcher

- **Checklist interface.** A modern WPF window with a toggle for every task, a live counter such as "11 of 14 items selected", a progress bar and one Install button.
- **Sequential and Parallel queues.** Tasks in **Sequential** run one after another in their configured order, which is ideal for prerequisites such as runtimes. When they finish, the selected **Parallel** tasks start together, which suits independent apps.
- **Presets.** `Standard` uses each task's default selection and `Everything` selects all. Your own presets, such as "Office PC", appear as tabs. The **Custom** tab is selected automatically when you change a toggle by hand.
- **Quick selection.** **All** and **None** buttons for each list.
- **Five task types.** `.exe`, `.msi`, `.bat`, `.cmd` and `.reg`, with configurable arguments.
- **Smart MSI handling.** Adds `/norestart` and a verbose package log unless you set your own.
- **Exit-code awareness.** Exit code `3010` is reported as "restart required". You can mark extra exit codes as success or ignore a task's exit code.
- **Automatic retry.** If Windows reports that another installation is already running (exit code `1618`), the launcher waits 20 seconds and retries the task, up to 3 times.
- **Missing-file detection.** Tasks whose file is not on the disc are marked "file missing" and reported in the Log instead of silently skipped.
- **Live Log tab.** Per-task state, exit codes, failures and restart requests. The same log is saved on disk.
- **Optional auto-start.** A countdown can start the default selection without anyone touching the keyboard. Any click or key cancels it.
- **Administrator elevation.** The CMD entry point asks for admin rights once, so silent installs and registry changes work.
- **Dark and light themes.** The accent color adapts to your wallpaper or a color you choose.
- **Custom wallpaper.** Pick an image or a solid color, and hide the background command window.
- **Portable and local.** It runs from the folder or mounted ISO it starts from. No telemetry, no network access and no extra PowerShell modules.

### The Config Editor

- **A full GUI for `config.json`.** You never have to edit JSON by hand.
- **Task management.** Add, copy, delete and reorder tasks, and move them between the Sequential and Parallel lists.
- **Silent-switch detection.** One click reads an installer and suggests the right switches. See [Silent switches and detection](#silent-switches-and-detection).
- **Preset builder.** Create presets with toggles, start from the Standard selection, or select all or none.
- **Settings page.** Default preset, auto-start countdown, pause between Sequential tasks, wallpaper and console visibility.
- **Check page.** Validates the whole kit before you build the ISO: missing files, invalid task definitions, duplicate task ids and duplicate preset names.
- **Safe saving.** The editor warns about unsaved changes, keeps a `config.json.bak` backup before every save and preserves unknown keys in your file.
- **Run launcher.** Opens the launcher right from the editor so you can test straight away.

## Requirements

- **Windows 10 or Windows 11** with **Windows PowerShell 5.1** and WPF. Both are built into these versions. Older versions such as Windows 7 and 8.1 are not supported. The interface relies on the Segoe MDL2 Assets and Segoe Fluent Icons fonts, which older Windows versions do not include, and the app has not been tested there.
- Permission to run PowerShell scripts through the CMD files. They start PowerShell with `-ExecutionPolicy Bypass` for that run only.
- Installer files for the programs you want to install. They are not included. Use offline installers when the customer PC will have no internet access.
- An ISO creation tool, if you want to ship the kit on a disc.

## Quick start

1. Download the ZIP from the [latest release](https://github.com/moein8668-git/Application-Installer/releases/latest) and extract it to a writable folder.
2. Put your installer files in the same folder. A subfolder such as `Installers\` keeps things tidy, but it is optional. Any path inside the folder works.
3. Open **`0.Config Editor.cmd`**, point each task at its installer file, add the silent switches and press **Save**.
4. Open **`0.Application Installer.cmd`**, approve the administrator prompt, review the selection and press **Install**.

## Project layout

| File | Purpose |
| --- | --- |
| `0.Application Installer.cmd` | Opens the launcher. It requests administrator rights. |
| `0.Config Editor.cmd` | Opens the editor when you prepare the kit. |
| `ApplicationLauncher.ps1` | The launcher application. |
| `ConfigEditor.ps1` | The editor application. |
| `config.example.json` | The public sample configuration. |
| `config.json` | Your own configuration, created by the editor. Until you save one, the apps read `config.example.json`. |
| `Background.png` | Wallpaper used by the sample configuration. |
| `Installers\` | Your installer files. Optional: the folder name is up to you. |
| `LICENSE` | GPL-3.0-only license text. |

Both CMD files find the scripts next to themselves, so the kit works from a path with spaces and from any drive letter. Keep the CMD files and the two PowerShell scripts together.

## Prepare the master folder

Do the preparation in a **writable folder on your own PC**. Once the folder becomes an ISO, that copy is read-only, so keep the original folder for the next update.

1. Put the project files in the folder.
2. Add your installer files. You can keep them in an `Installers` subfolder (optional, but the sample config uses it) or anywhere else inside the folder. The sample uses the 64-bit EXE installers of 7-Zip, Notepad++ and VLC.
3. Open **`0.Config Editor.cmd`**. Both apps read `config.example.json` until you save a local `config.json`. Edit the sample paths to match your real filenames, set the arguments each installer needs and save. Use the **Check** page to find missing files and invalid tasks.
4. Use your ISO tool to put the **contents** of the master folder at the root of the image. Include `config.json` and your installers.

### Example disc layout

| Location relative to the disc root | Purpose |
| --- | --- |
| `0.Application Installer.cmd` | Opens the installer with administrator privileges |
| `0.Config Editor.cmd` | Opens the editor |
| `ApplicationLauncher.ps1`, `ConfigEditor.ps1` | Application scripts |
| `config.json`, `config.example.json` | Your configuration and the public sample |
| `Background.png` | Background used by the sample configuration |
| `Installers\7zip-x64.exe`, `Installers\notepad-plus-plus-x64.exe`, `Installers\vlc-x64.exe` | Paths used by the sample |
| `LICENSE` | Project license |

## Use it on a customer PC

1. Mount the ISO in Windows Explorer.
2. Open **`0.Application Installer.cmd`** directly from the mounted drive and approve the administrator prompt.
3. Choose a preset and review the selected tasks on the **Sequential** and **Parallel** tabs.
4. Click **Install**. Watch progress on the Install page and details on the **Log** tab.

The launcher runs the selected sequential tasks one at a time in their configured order. When they finish, the selected parallel tasks start together. Put dependent packages, and installers that should run alone, in the sequential list. When the run ends, the Log shows failures and any restart requests.

## Supported task types

Set the task type in the editor to match the file you select.

| File | Launcher behaviour |
| --- | --- |
| `.exe` | Runs the executable from its own folder. The Arguments field is passed to the installer as entered. Silent switches depend on the installer. |
| `.msi` | Installs through `msiexec /i` with your arguments. The launcher adds `/norestart` unless a restart switch is present, and requests a verbose package log unless you supplied a logging switch. |
| `.bat` | Runs via `cmd.exe /c` from the script's folder. Configured arguments follow the filename and are available to the batch file as `%1`, `%2` and so on. |
| `.cmd` | Starts the command script directly from its folder. In version 2.3.5g this task type does not forward the Arguments field. |
| `.reg` | Imports the registry file silently using `regedit.exe /s`. The window is hidden and custom task arguments are ignored. |

## Silent switches and detection

An **argument** is extra text you pass to an installer to tell it how to run. Double-click a 7-Zip EXE and you get a wizard. Run the same file with `/S` and it installs without waiting for you. That option is called a *silent switch*. Every installer framework has its own switches, and spelling and case matter: for NSIS-based installers `/S` works but `/s` does not.

Finding the right switch for every installer is the slowest part of building a kit, so the Config Editor does it for you.

![Detect silent switch in the Config Editor](images/editor-detect.png)

### How detection works

Select a task, then click **Detect silent switch** in the Tasks page. The editor:

1. **Reads the file but never runs it.** It scans the beginning (4 MB) and end (1 MB) of the EXE for the signatures that installer frameworks leave behind. It also checks UTF-16 text.
2. **Identifies the installer engine.** It compares those signatures with 15 built-in rules.
3. **Reads the file's identity.** It looks at the file name and the product, company and description fields to recognize well-known software. There are 5 built-in profiles.
4. **Shows a verdict with a confidence level**, for example *Detected: NSIS (Nullsoft) (90% sure)*, followed by one or more clickable suggestions and notes.
5. **Fills the field when you click a suggestion.** It replaces the task's Arguments. Click **Save** to keep it.

For an **MSI**, the editor reads the package directly, without installing it. It shows the product name, version and manufacturer, suggests `/qn` (silent) or `/qb` (progress bar only), and lists the public properties you can set, such as `ALLUSERS` or `INSTALLDIR`. The launcher adds `/norestart` and a verbose log by itself.

### What it recognizes

| Type | Detected engines and tools |
| --- | --- |
| Installer engines | Inno Setup, NSIS, WiX Burn bundles, Advanced Installer, InstallShield, Wise, InstallAware, Setup Factory, install4j, BitRock InstallBuilder, Qt Installer Framework, Squirrel |
| Wrappers (self-extractors) | 7-Zip SFX, WinRAR SFX, IExpress |
| Known software | Mozilla Firefox and Thunderbird, Adobe Acrobat Reader, Java, 7-Zip, WinRAR |
| Packages | MSI (read directly) |

Notes from the built-in knowledge base are shown with each result. For example, Inno Setup notes include how to set the install folder or write a log, and NSIS notes warn that `/D=` must be the last argument.

### Self-extracting wrappers

Many downloads are an SFX wrapper around the real installer. The switches for the wrapper are not the ones you need. If **7-Zip** is installed on your PC, or `7z.exe` sits beside the editor, the editor opens the wrapper, finds the inner installer, detects *that* one and suggests the inner switches. For IExpress wrappers it builds the full `/Q:A /C:"..." /R:N` command line for you. It also shows the SFX configuration text when it can read it.

### When it cannot identify an installer

The editor says so and offers common guesses (`/S`, `/silent`, `/quiet`, `/qn`). Use these tools to find out more:

- **Run with /?** and **Run with /help** actually **launch the EXE** in a separate window after you confirm, then read what it printed. Silent-looking switches in that output become clickable suggestions that are added to the current arguments. Some installers ignore a help request and start setup instead, so use these on a spare PC.
- Check the publisher's deployment guide.
- Test every suggestion on a spare PC or virtual machine before rebuilding the ISO. Vendors can customize their installers, and a detection is a well-informed suggestion, not a guarantee.

### Extend the knowledge base

The rules live as plain JSON text inside `ConfigEditor.ps1` (`$script:InstallerDbJson`), with source links for each rule. Add your own engine (a byte-string marker found in the installer and its switch) or a vendor profile (a name pattern and its switch).

### Common switches

| Installer | Example arguments |
| --- | --- |
| 7-Zip EXE and other NSIS installers | `/S` |
| MSI package | `/qn` for no UI, or `/qb` for basic progress |
| Inno Setup | `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-` |
| WiX Burn bundle | `/quiet /norestart` |

## Install order, presets and auto-start

- **Order.** In the sample, 7-Zip is in the Sequential queue, and Notepad++ and VLC are in Parallel. If you tick all three, 7-Zip finishes first, then the other two start together.
- **Presets.** `Standard` uses each task's "Selected by default" setting and `Everything` ticks all tasks. Create named presets in the editor for combinations you use often, then pick the whole list in one click.
- **Pause between Sequential tasks.** An optional delay, described [below](#pause-between-sequential-tasks).
- **Auto-start.** The sample uses `0` seconds, so the technician starts the run manually. Set a countdown in Settings to start the default selection automatically. Any click or key cancels the countdown.

### Pause between Sequential tasks

Some installers hand control back before they have finished. A setup can exit while a background service, a driver or a cleanup step is still running, and the next installer then fails or reports that Windows Installer is busy. The pause gives the previous installer time to settle.

Set it under **Settings → Pause after each Sequential task**, or in `config.json`:

```json
"settings": { "sequentialDelayMs": 3000 }
```

- The value is in **milliseconds**. `3000` is three seconds and `0` turns the pause off, which is the default.
- The pause starts when a Sequential task has finished and runs before the next task starts. It also runs after the last Sequential task when Parallel tasks follow, so they do not start on top of a half-finished installer. It never runs after the final task of the whole run.
- **Parallel** tasks start together as before and are not delayed against each other.
- The launcher checks its queue about every 0.4 seconds, so the real pause can be up to 0.4 seconds longer than the value you set.
- The Log shows `Waiting 3000 ms before the next task...` and the status bar shows the same message while it waits.
- A value that is not a whole number, or is negative, is ignored by the launcher and treated as `0`. Values above 600000 are capped to 600000. The editor shows a hint as you type and the **Check** page reports the same problems.
- A task that reports Windows Installer as busy is still retried later, after its own separate wait. The pause does not replace that wait.

## Config Editor

Open it with `0.Config Editor.cmd`. It is a separate window for everything you would otherwise edit in `config.json`.

![Config Editor with the sample task list](images/editor-preview.png)

| Page | What it does |
| --- | --- |
| **Tasks** | Add, copy, delete and reorder tasks, and move them between the Sequential and Parallel lists. Edit the name, file, type, arguments and options. Detect silent switches. |
| **Presets** | Create, duplicate and edit named presets from your task list. |
| **Settings** | Auto-start countdown, the preset selected on startup, the pause between Sequential tasks, wallpaper or solid color, and hiding the background console. |
| **Check** | Validates the whole kit before you build the ISO. |
| **About** | Version, author, license and project link. |

### Tasks

The left side lists the tasks in the current queue, with a type badge for each. The right side edits the selected task:

- **Name** is what appears in the launcher.
- **File** is a path relative to the launcher folder. **Browse** picks a file and shows "File found" or "file missing" immediately.
- **Type** is REG, EXE, MSI, BAT or CMD. A hint under the selector explains how the launcher runs that type.
- **Arguments** holds the silent switches. **Detect silent switch**, **Run with /?** and **Run with /help** sit right under the field.
- **Selected by default** controls whether the task is ticked in the Standard preset.
- **Ignore the exit code** always counts the task as successful.
- **Hide the console window** applies to `.bat` and `.cmd` tasks.
- **Extra success exit codes** lists codes other than `0` that you accept as success, for example `0, 1638`.
- The task `id` is shown at the bottom. Presets use it, and it never changes when you rename the task.

The buttons under the list add, duplicate and delete a task, move it up or down, and move it to the other queue.

### Presets

A preset is a ready-made selection. `Standard` (each task's default flag) and `Everything` are built in. Create your own, give each one a name and optional description (shown as a tooltip in the launcher) and toggle tasks on or off. **From Standard**, **All** and **None** help you start quickly.

![Preset builder in the Config Editor](images/editor-presets.png)

### Settings

Set the auto-start countdown (0 means never start by itself), choose which preset opens first, tick **Hide the background console on next launch**, and choose a wallpaper image, a solid color or reset to the default look.

![Settings page in the Config Editor](images/editor-settings.png)

### Check

Press **Check** before you build the ISO. The editor lists errors and warnings for missing files, invalid task definitions, duplicate task ids and duplicate preset names, or confirms that everything looks good.

### Saving

**Save** writes `config.json` next to the scripts in UTF-8. Before every save the editor copies the old file to `config.json.bak`, and it preserves keys it does not know about. If you close the editor with unsaved changes, it asks what to do. **Run launcher** opens the launcher so you can test the result right away.

## Configuration reference

Both apps read `config.json` from the script folder. If it does not exist, they read `config.example.json`.

```json
{
  "settings": {
    "autoStartSeconds": 0,
    "sequentialDelayMs": 0,
    "defaultPreset": "Standard",
    "hideConsole": false,
    "backgroundColor": "",
    "backgroundImage": "Background.png"
  },
  "presets": [
    { "name": "Utilities", "tasks": ["7zip", "notepad-plus-plus"] }
  ],
  "sequential": [
    { "id": "7zip", "name": "7-Zip", "file": "Installers\\7zip-x64.exe", "type": "exe", "args": "/S", "selected": true }
  ],
  "parallel": [
    { "id": "notepad-plus-plus", "name": "Notepad++", "file": "Installers\\notepad-plus-plus-x64.exe", "type": "exe", "args": "/S", "selected": true },
    { "id": "vlc", "name": "VLC media player", "file": "Installers\\vlc-x64.exe", "type": "exe", "args": "/S", "selected": true }
  ]
}
```

### `settings`

| Field | Type | Description |
| --- | --- | --- |
| `autoStartSeconds` | number | Seconds before the default selection starts on its own. `0` disables auto-start. The maximum is 600. |
| `sequentialDelayMs` | number | Pause in milliseconds after each Sequential task, before the next task starts. `0` means no pause. The maximum is 600000 (10 minutes). Parallel tasks are not affected. See [Pause between Sequential tasks](#pause-between-sequential-tasks). |
| `defaultPreset` | string | Preset selected when the launcher opens, such as `Standard`, `Everything` or one of your presets. |
| `hideConsole` | boolean | Hides the background command window on the next launch through either CMD file. |
| `backgroundColor` | string | Optional solid color in `#RRGGBB` form. Leave empty to use the image or default theme. |
| `backgroundImage` | string | File name of a PNG, JPG, JPEG or BMP placed directly beside the scripts. |

### `presets`

Each preset has a `name` and a `tasks` array containing task `id` values. A task id never changes when you rename the task, so presets keep working.

### Tasks (`sequential` and `parallel`)

| Field | Type | Description |
| --- | --- | --- |
| `id` | string | Stable identifier used by presets. |
| `name` | string | The name shown in the launcher. |
| `file` | string | Relative path to the file, such as `Installers\App.exe`. |
| `type` | string | `exe`, `msi`, `bat`, `cmd` or `reg`. |
| `args` | string | Optional arguments, such as a silent switch. |
| `selected` | boolean | Whether the task is ticked by default. |
| `ignoreExitCode` | boolean | Optional. Counts the task as successful whatever it returns. |
| `hiddenWindow` | boolean | Optional. Hides the window for `.bat` and `.cmd` tasks. |
| `successCodes` | number[] | Optional. Extra exit codes that count as success. |

### Path rules

- Keep every package inside the master folder and use **relative paths**. The launcher rejects absolute paths, paths that leave the root and relative paths that pass through reparse points.
- A package can be in the root or in a subfolder, for example `Installers\`.
- The background image must be directly in the root, not in a subfolder.

## Customize the kit

- **Wallpaper.** Put a PNG, JPEG or BMP beside the CMD files and pick it under **Settings → Choose image**. The config stores only the file name, for example `"backgroundImage": "Background.png"`. The accent color adapts to the picture in both themes. You can also choose a solid color or reset the theme.
- **Console.** Under Settings, tick **Hide the background console on next launch** to tuck the command window away, or clear the box to see it. Press **Save**. It applies the next time you start either app from its CMD file. Individual task windows have their own setting.
- **Theme.** Both apps start dark. Use the **Light theme** button in the sidebar to switch.
- **Updates.** Change packages and presets in the writable master folder, then build a new ISO. A mounted ISO is read-only.

## Logs and troubleshooting

When an install fails, open the **Log** tab and look for the application name. You can see whether the launcher found the file, what exit code setup returned and whether a restart is due.

The session log and default MSI package logs are written on the customer PC to:

```text
%TEMP%\AppInstaller_Logs
```

Paste that path into the Explorer address bar to open it, even after you close the launcher.

| Problem | What to try |
| --- | --- |
| "file missing" next to a task | Check the path in the editor and use the **Check** page. Rebuild the ISO if the file is absent from the disc. |
| An installer shows its wizard | The arguments are missing or wrong for that installer. Use **Detect silent switch** and test on a spare PC. |
| An `.msi` fails | Open the MSI log in `%TEMP%\AppInstaller_Logs` and look for the first `Return value 3` entry. |
| A `.cmd` task ignores arguments | This is expected in 2.3.5g. Use a `.bat` task instead. |
| Nothing happens after the CMD opens | Approve the UAC prompt. Without administrator rights, some installers fail. |
| The wallpaper does not show | The image must be a PNG, JPG, JPEG or BMP placed directly beside the scripts. |

## Contributing

Issues and pull requests are welcome. For code changes, please:

1. Fork the repository and create a branch.
2. Keep the two-script layout: logic stays in `ApplicationLauncher.ps1` and `ConfigEditor.ps1`.
3. Test on Windows PowerShell 5.1. Both apps include non-destructive snapshot modes for checking the UI without running any installer: `ApplicationLauncher.ps1 -DryRunSnapshotDir <folder>` and `ConfigEditor.ps1 -ConfigPath <config> -SnapshotDir <folder>`. Use a temporary config when you try them, because the editor snapshot run saves its config.
4. Describe what you changed and how you tested it.

If you share a modified version, keep it under the same license and make the corresponding source available to recipients.

## Disclaimer and project status

This project is open source and provided **"AS IS"** under the GPL-3.0-only license, with no warranty. Test your kit on a spare PC before using it with customers.

This is a personal side project, so I may not have the capacity for regular bug fixes, new features or dedicated support. **Pull requests for maintenance and new features are welcome.**

Third-party installer binaries are not included. You supply them separately and must follow their own licenses.

## License

Created by **moein**. The project code is available under the [GNU General Public License, version 3 only](LICENSE). Third-party installer binaries are supplied separately. [Project repository](https://github.com/moein8668-git/Application-Installer)
