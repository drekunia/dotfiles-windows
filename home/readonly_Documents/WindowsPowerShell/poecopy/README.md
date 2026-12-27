# `poecopy`

A lightweight PowerShell clipboard watcher for **Path of Exile 1 & 2** that aggregates multiple copied items (`Ctrl+C` or `Ctrl+Alt+C`) into a single clipboard batch or `.txt` file—handy for dumping stash tabs into AI chats or sharing gear with friends without constantly alt-tabbing.

> **ToS Note:** `poecopy` only monitors the Windows clipboard passively. It never reads game memory, hooks the game client, or sends inputs.

## Features

- **Clipboard or File Mode:** Combine items directly in your clipboard (default) or append them cleanly to a `.txt` file on your Desktop (OneDrive Desktop supported).
- **Supports `Ctrl+C` and `Ctrl+Alt+C`:** Captures both standard copies and advanced mod descriptions (tiers & roll ranges).
- **Smart Deduplication (`-NoDuplicates`):** Skips duplicate items, loads existing items when resuming a `.txt` file across sessions, and automatically upgrades an existing `Ctrl+C` entry in-place if you re-copy it with `Ctrl+Alt+C` (even when hybrid mods split or reorder).
- **Interactive Controls:** Pause/resume for price-check overlays, manually restore your batch, or auto-restore on exit.
- **Noise-Free & Resilient:** Ignores non-PoE clipboard text/images and pasted multi-item batches, works across PoE client languages, and retries safely on clipboard or OneDrive file locks.
- **Cross-Version:** Works on both Windows PowerShell 5.1 and PowerShell 7.

## Installation

Paste this once in PowerShell (run it in whichever PowerShell version you normally use):

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
$dir = Join-Path (Split-Path $PROFILE) "poecopy"
New-Item -ItemType Directory $dir -Force | Out-Null
irm "https://raw.githubusercontent.com/drekunia/dotfiles-windows/main/home/readonly_Documents/WindowsPowerShell/poecopy/poecopy.ps1" -OutFile "$dir\poecopy.ps1"
if (Test-Path "$dir\poecopy.ps1") {
    $line = '. "$PSScriptRoot\poecopy\poecopy.ps1"'
    if (!(Test-Path $PROFILE) -or !(Select-String $PROFILE -SimpleMatch $line -Quiet)) { Add-Content $PROFILE "`r`n$line" }
    . $PROFILE
}
```

To update later, re-run the same snippet—it overwrites `poecopy.ps1` without duplicating the line in your `$PROFILE`.

## Usage

1. Run `poecopy` in PowerShell.
2. Switch to Path of Exile, hover over items, and press `Ctrl+C` (or `Ctrl+Alt+C` to include mod tiers and roll ranges).
3. Paste (`Ctrl+V`) into Discord, an AI chat, or a text editor—all copied items are combined in order.

### Options

Options can be combined freely.

| Command / Flag | Description |
| :--- | :--- |
| `poecopy` | Clipboard mode (default). Keeps duplicates so identical items (waystones, essences, bases) are all counted. |
| `-NoDuplicates` | Skips duplicate items and upgrades `Ctrl+C` entries to `Ctrl+Alt+C` when re-copied. In file mode, loads existing items from the `.txt` file first so resuming across sessions still avoids duplicates. |
| `-File` | Saves items to `poe_stash.txt` on your Desktop instead of modifying the clipboard. |
| `poecopy rings` | Shorthand for `-Name rings`; saves to `poe_rings.txt` on your Desktop. |
| `-Clear` | Empties the target `.txt` file before starting a new capture session. |
| `-OutDir "D:\PoE"` | Saves the `.txt` file to a custom directory (created automatically if missing). |

**Examples:**

```powershell
poecopy -NoDuplicates
poecopy rings -NoDuplicates -Clear
poecopy -File -OutDir "D:\PoE"
```

### Terminal Controls

While `poecopy` is running:

| Key | Action |
| :--- | :--- |
| `P` | **Pause / Resume** watching (useful before price-checking with overlays like Exiled Exchange 2 so checked items aren't captured). |
| `R` | **Restore** *(clipboard mode)* — puts your combined item batch back onto the clipboard if you copied unrelated text. |
| `Q` or `Ctrl+C` | **Stop** watching. In clipboard mode, automatically restores your combined batch if the clipboard was overwritten. |

## Uninstall

Run this in the same PowerShell version you installed it in to delete the `poecopy` folder and remove the loader line from your `$PROFILE`:

```powershell
Remove-Item (Join-Path (Split-Path $PROFILE) "poecopy") -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path $PROFILE) {
    $line = '. "$PSScriptRoot\poecopy\poecopy.ps1"'
    $kept = @(Get-Content $PROFILE | Where-Object { "$($_)".Trim() -ne $line })
    Set-Content -Path $PROFILE -Value $kept
}
Remove-Item Alias:poecopy, Function:Watch-PoeCopy -ErrorAction SilentlyContinue
```

