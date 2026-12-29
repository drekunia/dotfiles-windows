# poecopy

A lightweight Windows PowerShell clipboard watcher for **Path of Exile 1 & 2** that lets you hover over multiple items in-game, press `Ctrl+C` on each one, and batch them all together without alt-tabbing back and forth.

Useful for sharing stash dumps with friends, Discord build-help channels, or AI chats for gear sorting and reviews.

## Security & ToS

- **Single readable script:** Plain-text `.ps1` file with no compiled `.exe` or external dependencies.
- **Passive clipboard watcher only:** Does not read game memory, hook the client, or send any inputs.
- **Why there is embedded C# (`Add-Type`):** The script uses standard Windows clipboard APIs (`user32.dll` / `kernel32.dll`) to track `GetClipboardSequenceNumber()` (so consecutive identical items are still detected), read/write the clipboard safely when another app briefly locks it, and restore your batch cleanly on `Ctrl+C`.

## Requirements

- Windows with **Windows PowerShell 5.1** or **PowerShell 7+**
- Path of Exile 1 or Path of Exile 2

## Installation

You can just copy/download [`poecopy.ps1`](./poecopy.ps1) if you have your PowerShell already set up.

If you're not sure, run this in PowerShell:

```powershell
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force
if ($PSVersionTable.PSVersion.Major -lt 6) { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 }
$dir = Join-Path (Split-Path $PROFILE) "poecopy"
[void][System.IO.Directory]::CreateDirectory($dir)
irm "https://raw.githubusercontent.com/drekunia/dotfiles-windows/main/home/readonly_Documents/WindowsPowerShell/poecopy/poecopy.ps1" -OutFile "$dir\poecopy.ps1"
if ($?) {
    $line = '. "$PSScriptRoot\poecopy\poecopy.ps1"'
    if (Test-Path -LiteralPath $PROFILE) {
        $sr = [System.IO.StreamReader]::new($PROFILE, [System.Text.UTF8Encoding]::new($false), $true)
        try { $text = $sr.ReadToEnd(); $enc = $sr.CurrentEncoding } finally { $sr.Dispose() }
        if (@($text -split "\r?\n" | ForEach-Object { $_.Trim() }) -notcontains $line) {
            $nl = if ($text -match "\r\n" -or $text -notmatch "\n") { "`r`n" } else { "`n" }
            $sep = if ($text.Length -eq 0 -or $text.EndsWith("`n")) { "" } else { $nl }
            [System.IO.File]::WriteAllText($PROFILE, $text + $sep + $line + $nl, $enc)
        }
    }
    else {
        [System.IO.File]::WriteAllText($PROFILE, "$line`r`n", [System.Text.UTF8Encoding]::new($false))
    }
    . "$dir\poecopy.ps1"
}
```

Re-run the same command anytime to update to the latest version (it will not duplicate the line in your `$PROFILE`).

## Quick Start

1. Run `poecopy` in PowerShell.
2. In-game, hover over items and press `Ctrl+C` on each one.
3. Press `Ctrl+V` into Discord, a chat, or a text editor—every item you copied is already batched together in order, separated by blank lines.
4. Press `Q` or `Ctrl+C` in PowerShell when you're done.

## Usage & Options

By default, `poecopy` runs in **Clipboard mode**. Passing `-File`, a custom filename, `-OutDir`, or `-Clear` switches to **File mode** (saving UTF-8 `.txt` files to your Desktop by default, including OneDrive-redirected Desktops).

| Command | Behavior |
| :--- | :--- |
| `poecopy` | **Clipboard mode:** batches copied items directly onto your clipboard. |
| `poecopy -NoDuplicates` | Clipboard mode, skipping exact duplicates. |
| `poecopy -File` | **File mode:** appends items to `Desktop\poe_stash.txt`. |
| `poecopy rings` | Saves to `Desktop\poe_rings.txt` (leading `poe_` and trailing `.txt` are handled automatically). |
| `poecopy rings -Clear` | Clears `Desktop\poe_rings.txt` before starting a fresh batch. |
| `poecopy rings -NoDuplicates` | Appends to `Desktop\poe_rings.txt`, loading existing items first to skip exact duplicates. |
| `poecopy rings -OutDir "D:\PoE"` | Saves to `D:\PoE\poe_rings.txt` (creates the folder if it doesn't exist). |

### Parameters

- **`-Name <string>`** *(positional)* — Custom suffix for `poe_<name>.txt`. Automatically enables File mode.
- **`-File`** — Enables File mode using the default `poe_stash.txt`.
- **`-OutDir <path>`** — Custom output directory (defaults to your Windows Desktop). Automatically enables File mode.
- **`-Clear`** — Empties the target `.txt` file before watching. Automatically enables File mode.
- **`-NoDuplicates`** — Skips exact duplicate items (duplicates are kept by default so identical currency, waystones, essences, or bases are still counted).

## Controls (While Running)

Focus the PowerShell window and press:

- **`P`** — Pause / resume watching.
- **`R`** — Restore your current batch back to the clipboard *(Clipboard mode only—handy if you copied unrelated text mid-session)*.
- **`Q`** or **`Ctrl+C`** — Stop watching. In Clipboard mode, if something else overwrote your clipboard before exiting, your batch is automatically restored.

## Features & Notes

- **Filters out non-PoE content:** Ignores regular text, images, files, text over 32 KB, and already-batched item dumps so copying from Discord or a `.txt` file won't pollute your batch.
- **Price-check overlays (Exiled Exchange 2 / Awakened PoE Trade):** In Clipboard mode, press `P` to pause before price-checking so `poecopy` doesn't overwrite the clipboard before the overlay reads it. **File mode never writes to the clipboard**, making it the safest option if you price-check frequently.
- **Multi-language clients:** Validates standard `Item Class:` / `Rarity:` headers across English, German, French, Spanish, Portuguese, and non-Latin PoE clients (Russian, Korean, Japanese, Chinese, Thai).
- **OneDrive & editor friendly:** File reads/writes automatically retry if the target `.txt` file is briefly locked by OneDrive sync or an open text editor, and preserve clean blank-line separation even if the file was edited manually.
- **Duplicate edge case:** Because `-NoDuplicates` uses exact text matching, copying the same item from an unpriced tab vs. a priced public stash tab (which includes a trailing `Note: ~price ...` line) counts as two distinct items.

## Uninstall

Just delete the script and profile changes you made to load it, obviously.

If you are not sure how to do it, run this:

```powershell
Remove-Item -LiteralPath (Join-Path (Split-Path $PROFILE) "poecopy") -Recurse -Force -ErrorAction SilentlyContinue
if (Test-Path -LiteralPath $PROFILE) {
    $line = '. "$PSScriptRoot\poecopy\poecopy.ps1"'
    $sr = [System.IO.StreamReader]::new($PROFILE, [System.Text.UTF8Encoding]::new($false), $true)
    try {
        $text = $sr.ReadToEnd()
        $enc = $sr.CurrentEncoding
    }
    finally {
        $sr.Dispose()
    }
    $lines = $text -split "\r?\n"
    $kept = @($lines | Where-Object { $_.Trim() -ne $line })
    if ($kept.Count -ne $lines.Count) {
        $nl = if ($text -match "\r\n") { "`r`n" } else { "`n" }
        [System.IO.File]::WriteAllText($PROFILE, ($kept -join $nl), $enc)
    }
}
Remove-Item Alias:poecopy, Function:Watch-PoeCopy -ErrorAction SilentlyContinue
```

