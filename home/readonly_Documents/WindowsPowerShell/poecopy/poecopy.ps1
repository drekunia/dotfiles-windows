function Watch-PoeCopy {
    [CmdletBinding()]
    param (
        [Parameter(Position = 0)]
        [string]$Name,

        [string]$OutDir = [Environment]::GetFolderPath('Desktop'),

        [switch]$File,

        [switch]$Clear,

        [switch]$NoDuplicates
    )

    if (-not ("PoeCopyClipboardV2" -as [type])) {
        Add-Type -TypeDefinition '
            using System;
            using System.Runtime.InteropServices;
            using System.Threading;

            public sealed class PoeCopyReadResult {
                public bool Ok;
                public string Text;
                public uint Seq;
            }

            public static class PoeCopyClipboardV2 {
                private const uint CF_UNICODETEXT = 13;
                private const uint GMEM_MOVEABLE = 0x0002;

                [DllImport("user32.dll")]
                public static extern uint GetClipboardSequenceNumber();

                [DllImport("user32.dll", SetLastError = true)]
                private static extern bool OpenClipboard(IntPtr hWndNewOwner);

                [DllImport("user32.dll", SetLastError = true)]
                private static extern bool CloseClipboard();

                [DllImport("user32.dll", SetLastError = true)]
                private static extern bool EmptyClipboard();

                [DllImport("user32.dll")]
                private static extern bool IsClipboardFormatAvailable(uint format);

                [DllImport("user32.dll", SetLastError = true)]
                private static extern IntPtr GetClipboardData(uint uFormat);

                [DllImport("user32.dll", SetLastError = true)]
                private static extern IntPtr SetClipboardData(uint uFormat, IntPtr hMem);

                [DllImport("kernel32.dll", SetLastError = true)]
                private static extern IntPtr GlobalAlloc(uint uFlags, UIntPtr dwBytes);

                [DllImport("kernel32.dll", SetLastError = true)]
                private static extern IntPtr GlobalLock(IntPtr hMem);

                [DllImport("kernel32.dll", SetLastError = true)]
                private static extern bool GlobalUnlock(IntPtr hMem);

                [DllImport("kernel32.dll", SetLastError = true)]
                private static extern IntPtr GlobalFree(IntPtr hMem);

                public static PoeCopyReadResult ReadClipboardText() {
                    PoeCopyReadResult result = new PoeCopyReadResult();
                    if (!OpenClipboard(IntPtr.Zero)) {
                        result.Ok = false;
                        return result;
                    }

                    try {
                        result.Seq = GetClipboardSequenceNumber();
                        if (!IsClipboardFormatAvailable(CF_UNICODETEXT)) {
                            result.Ok = true;
                            result.Text = null;
                            return result;
                        }

                        IntPtr hData = GetClipboardData(CF_UNICODETEXT);
                        if (hData == IntPtr.Zero) {
                            result.Ok = false;
                            return result;
                        }

                        IntPtr ptr = GlobalLock(hData);
                        if (ptr == IntPtr.Zero) {
                            result.Ok = false;
                            return result;
                        }

                        try {
                            result.Text = Marshal.PtrToStringUni(ptr);
                            result.Ok = true;
                            return result;
                        }
                        finally {
                            GlobalUnlock(hData);
                        }
                    }
                    finally {
                        CloseClipboard();
                    }
                }

                private static bool TrySetClipboardText(string text) {
                    if (text == null) return false;
                    if (!OpenClipboard(IntPtr.Zero)) return false;

                    try {
                        if (!EmptyClipboard()) return false;

                        int bytes = (text.Length + 1) * 2;
                        IntPtr hGlobal = GlobalAlloc(GMEM_MOVEABLE, (UIntPtr)bytes);
                        if (hGlobal == IntPtr.Zero) return false;

                        IntPtr ptr = GlobalLock(hGlobal);
                        if (ptr == IntPtr.Zero) {
                            GlobalFree(hGlobal);
                            return false;
                        }

                        try {
                            Marshal.Copy(text.ToCharArray(), 0, ptr, text.Length);
                            Marshal.WriteInt16(ptr, text.Length * 2, 0);
                        }
                        finally {
                            GlobalUnlock(hGlobal);
                        }

                        if (SetClipboardData(CF_UNICODETEXT, hGlobal) == IntPtr.Zero) {
                            GlobalFree(hGlobal);
                            return false;
                        }

                        return true;
                    }
                    finally {
                        CloseClipboard();
                    }
                }

                public static bool SetClipboardText(string text, int retries, int delayMs) {
                    for (int i = 0; i < retries; i++) {
                        if (TrySetClipboardText(text)) return true;
                        Thread.Sleep(delayMs);
                    }
                    return false;
                }

                public static void WriteColored(string text, ConsoleColor color) {
                    try {
                        ConsoleColor prev = Console.ForegroundColor;
                        Console.ForegroundColor = color;
                        Console.WriteLine(text);
                        Console.ForegroundColor = prev;
                    }
                    catch {
                        Console.WriteLine(text);
                    }
                }
            }
        '
    }

    function Get-PoeHeaderAt {
        param(
            [string[]]$Lines,
            [int]$Index,
            [string]$ExpectedClassLabel = "",
            [string]$ExpectedRarityLabel = ""
        )

        if ($Index + 3 -ge $Lines.Count) { return $null }

        for ($p = $Index - 1; $p -ge 0; $p--) {
            $prev = $Lines[$p].Trim()
            if ($prev -ne "") {
                if ($prev -eq '--------') { return $null }
                break
            }
        }

        $kvPattern = '^([^:\uFF1A/\s\d][^:\uFF1A/\d]{0,31})[:\uFF1A](?!//)\s*(\S.*)$'
        $l0 = $Lines[$Index].Trim()
        $l1 = $Lines[$Index + 1].Trim()

        if ($l0 -notmatch $kvPattern) { return $null }
        $classLabel = $Matches[1].Trim()
        $classVal = $Matches[2].Trim()
        if ($classVal.Length -gt 64 -or $classVal -match '[:\uFF1A+%]') { return $null }

        if ($l1 -notmatch $kvPattern) { return $null }
        $rarityLabel = $Matches[1].Trim()
        $rarityVal = $Matches[2].Trim()
        if ($classLabel -eq $rarityLabel) { return $null }
        if ($rarityVal.Length -gt 32 -or $rarityVal -match '[\d+:%\uFF1A]') { return $null }

        $isLatinHeader = ($classLabel -match '^[A-Za-z ''\u00C0-\u024F-]+$' -and $rarityLabel -match '^[A-Za-z ''\u00C0-\u024F-]+$')
        if ($isLatinHeader) {
            $pair = "$($classLabel.ToLowerInvariant())|$($rarityLabel.ToLowerInvariant())"
            $validLatinPairs = @(
                "item class|rarity",
                "gegenstandsklasse|seltenheit",
                "classe d'objet|raret$([char]0x00E9)",
                "clase de objeto|rareza",
                "classe de item|raridade",
                "classe do item|raridade"
            )
            if ($validLatinPairs -notcontains $pair) { return $null }
        }

        if ($ExpectedClassLabel -and $ExpectedRarityLabel -and $Index -gt 0 -and $Lines[$Index - 1].Trim() -ne "") {
            if ($classLabel -ne $ExpectedClassLabel -or $rarityLabel -ne $ExpectedRarityLabel) {
                return $null
            }
        }

        $sepIdx = -1
        if ($Lines[$Index + 3].Trim() -eq '--------') {
            $sepIdx = $Index + 3
        }
        elseif ($Index + 4 -lt $Lines.Count -and $Lines[$Index + 4].Trim() -eq '--------') {
            $sepIdx = $Index + 4
        }
        else {
            return $null
        }

        for ($k = $Index + 2; $k -lt $sepIdx; $k++) {
            $nameLine = $Lines[$k].Trim()
            if (-not $nameLine -or $nameLine -eq '--------' -or $nameLine.StartsWith('{')) {
                return $null
            }
        }

        $hasBodyAfter = $false
        for ($b = $sepIdx + 1; $b -lt $Lines.Count; $b++) {
            $bodyLine = $Lines[$b].Trim()
            if ($bodyLine -ne "") {
                $hasBodyAfter = ($bodyLine -ne '--------')
                break
            }
        }
        if (-not $hasBodyAfter) { return $null }

        return @{
            ClassLabel  = $classLabel
            RarityLabel = $rarityLabel
        }
    }

    function Test-PoeItemBlock {
        param([string]$Text)

        if ([string]::IsNullOrWhiteSpace($Text) -or $Text.Length -gt 32768) { return $false }

        $norm = $Text.TrimStart([char]0xFEFF).Trim() -replace "\r?\n", "`n"
        $lines = $norm -split "`n"

        $firstHeader = Get-PoeHeaderAt -Lines $lines -Index 0
        if (-not $firstHeader) { return $false }

        for ($i = 1; $i -lt $lines.Count; $i++) {
            if (Get-PoeHeaderAt -Lines $lines -Index $i -ExpectedClassLabel $firstHeader.ClassLabel -ExpectedRarityLabel $firstHeader.RarityLabel) {
                return $false
            }
        }

        return $true
    }

    function Split-PoeFileItems {
        param([string]$RawText)

        $result = [System.Collections.Generic.List[string]]::new()
        if ([string]::IsNullOrWhiteSpace($RawText)) { return $result }

        $clean = $RawText.TrimStart([char]0xFEFF) -replace "\r?\n", "`n"
        $lines = $clean -split "`n"

        $starts = [System.Collections.Generic.List[int]]::new()
        $firstClass = ""
        $firstRarity = ""

        for ($i = 0; $i -lt $lines.Count; $i++) {
            $hdr = Get-PoeHeaderAt -Lines $lines -Index $i -ExpectedClassLabel $firstClass -ExpectedRarityLabel $firstRarity
            if ($hdr) {
                $starts.Add($i)
                if (-not $firstClass) {
                    $firstClass = $hdr.ClassLabel
                    $firstRarity = $hdr.RarityLabel
                }
            }
        }

        for ($s = 0; $s -lt $starts.Count; $s++) {
            $startIdx = $starts[$s]
            $endIdx = if ($s + 1 -lt $starts.Count) { $starts[$s + 1] - 1 } else { $lines.Count - 1 }
            $chunk = (($lines[$startIdx..$endIdx]) -join "`n").Trim()
            if ($chunk) {
                $result.Add(($chunk -replace "\n", "`r`n"))
            }
        }

        return $result
    }

    function Read-FileSafe {
        param([string]$Path)

        for ($i = 0; $i -lt 5; $i++) {
            try {
                return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
            }
            catch {
                [System.Threading.Thread]::Sleep(80)
            }
        }
        return $null
    }

    function Clear-FileSafe {
        param([string]$Path)

        $utf8 = [System.Text.UTF8Encoding]::new($false)
        for ($i = 0; $i -lt 5; $i++) {
            try {
                [System.IO.File]::WriteAllText($Path, "", $utf8)
                return $true
            }
            catch {
                [System.Threading.Thread]::Sleep(80)
            }
        }
        return $false
    }

    function Add-ItemToFile {
        param(
            [string]$Path,
            [string]$ItemText
        )

        $utf8 = [System.Text.UTF8Encoding]::new($false)

        for ($i = 0; $i -lt 5; $i++) {
            try {
                $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::Read)
                try {
                    $len = $fs.Length
                    $prefix = ""

                    if ($len -gt 0) {
                        $readLen = [int][Math]::Min(4L, $len)
                        $buf = New-Object byte[] $readLen
                        [void]$fs.Seek(-$readLen, [System.IO.SeekOrigin]::End)
                        $actual = $fs.Read($buf, 0, $readLen)

                        $isBomOnly = ($len -eq 3 -and $actual -eq 3 -and $buf[0] -eq 0xEF -and $buf[1] -eq 0xBB -and $buf[2] -eq 0xBF)
                        if (-not $isBomOnly -and $actual -gt 0) {
                            $endsWithBlankLine =
                                ($actual -ge 4 -and $buf[$actual - 4] -eq 13 -and $buf[$actual - 3] -eq 10 -and $buf[$actual - 2] -eq 13 -and $buf[$actual - 1] -eq 10) -or
                                ($actual -ge 3 -and $buf[$actual - 3] -eq 10 -and $buf[$actual - 2] -eq 13 -and $buf[$actual - 1] -eq 10) -or
                                ($actual -ge 2 -and $buf[$actual - 2] -eq 10 -and $buf[$actual - 1] -eq 10)

                            if ($endsWithBlankLine) {
                                $prefix = ""
                            }
                            elseif ($buf[$actual - 1] -eq 10) {
                                $prefix = "`r`n"
                            }
                            else {
                                $prefix = "`r`n`r`n"
                            }
                        }
                    }

                    [void]$fs.Seek(0, [System.IO.SeekOrigin]::End)
                    $bytes = $utf8.GetBytes($prefix + $ItemText + "`r`n`r`n")
                    $fs.Write($bytes, 0, $bytes.Length)
                    $fs.Flush()
                    return $true
                }
                finally {
                    $fs.Dispose()
                }
            }
            catch {
                [System.Threading.Thread]::Sleep(80)
            }
        }

        return $false
    }

    $saveToFile = $File -or
        $PSBoundParameters.ContainsKey("Name") -or
        $PSBoundParameters.ContainsKey("OutDir") -or
        $PSBoundParameters.ContainsKey("Clear")

    $items = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new()
    $loadedTotal = 0

    if ($saveToFile) {
        $fileName = if ($Name) {
            $cleanedName = $Name.Trim() -replace '(?i)^poe_', '' -replace '(?i)\.txt$', ''
            if ($cleanedName.IndexOfAny([System.IO.Path]::GetInvalidFileNameChars()) -ge 0) {
                Write-Error "Invalid characters in -Name '$Name'. Avoid \ / : * ? `" < > |"
                return
            }
            if ($cleanedName) { $cleanedName } else { "stash" }
        }
        else {
            "stash"
        }

        if ([string]::IsNullOrWhiteSpace($OutDir)) {
            $OutDir = Join-Path $HOME "Desktop"
        }

        try {
            $OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
            [void][System.IO.Directory]::CreateDirectory($OutDir)
        }
        catch {
            Write-Error "Could not create or access directory '$OutDir': $($_.Exception.Message)"
            return
        }

        $outPath = Join-Path $OutDir "poe_$fileName.txt"

        if ($Clear -and (Test-Path -LiteralPath $outPath)) {
            if (-not (Clear-FileSafe -Path $outPath)) {
                Write-Error "Could not clear '$outPath' (file is locked by another process)."
                return
            }
        }
        elseif ($NoDuplicates -and (Test-Path -LiteralPath $outPath)) {
            $existing = Read-FileSafe -Path $outPath
            if ($null -eq $existing) {
                Write-Error "Could not read '$outPath' (file is locked by another process)."
                return
            }
            foreach ($normalizedExisting in @(Split-PoeFileItems -RawText $existing)) {
                $loadedTotal++
                [void]$seen.Add($normalizedExisting)
            }
        }
    }

    $combined = ""
    $lastSeq = [PoeCopyClipboardV2]::GetClipboardSequenceNumber()
    $lastWrittenSeq = $lastSeq
    $count = 0
    $paused = $false
    $stopRequested = $false

    $target = if ($saveToFile) { $outPath } else { "clipboard" }
    $modeInfo = if ($NoDuplicates) {
        if ($saveToFile -and $seen.Count -gt 0) {
            if ($loadedTotal -ne $seen.Count) {
                " [no-duplicates, loaded $($seen.Count) unique / $loadedTotal total]"
            }
            else {
                " [no-duplicates, loaded $($seen.Count) existing]"
            }
        }
        else {
            " [no-duplicates]"
        }
    }
    else {
        ""
    }
    $controls = if ($saveToFile) { "P to pause, Q/Ctrl+C to stop" } else { "P to pause, R to restore, Q/Ctrl+C to stop" }
    Write-Host "Watching clipboard -> $target$modeInfo ($controls)" -ForegroundColor Cyan

    try {
        while ($true) {
            try {
                while ([Console]::KeyAvailable) {
                    $keyInfo = [Console]::ReadKey($true)
                    $noCtrlAlt = ($keyInfo.Modifiers -band ([ConsoleModifiers]::Control -bor [ConsoleModifiers]::Alt)) -eq 0

                    if ($noCtrlAlt -and $keyInfo.Key -eq [ConsoleKey]::P) {
                        $paused = -not $paused
                        if ($paused) {
                            Write-Host "[Paused] Clipboard watching paused (press P to resume)" -ForegroundColor DarkYellow
                        }
                        else {
                            $lastSeq = [PoeCopyClipboardV2]::GetClipboardSequenceNumber()
                            Write-Host "[Resumed] Watching clipboard..." -ForegroundColor Cyan
                        }
                    }
                    elseif ($noCtrlAlt -and $keyInfo.Key -eq [ConsoleKey]::R -and -not $saveToFile) {
                        if ($combined) {
                            if ([PoeCopyClipboardV2]::SetClipboardText($combined, 5, 40)) {
                                $lastSeq = [PoeCopyClipboardV2]::GetClipboardSequenceNumber()
                                $lastWrittenSeq = $lastSeq
                                Write-Host "[Restored] Copied $($items.Count) item(s) back to clipboard" -ForegroundColor DarkCyan
                            }
                            else {
                                Write-Host "[Warn] Clipboard busy; press R again to retry" -ForegroundColor DarkYellow
                            }
                        }
                        else {
                            Write-Host "[Info] Nothing copied yet to restore" -ForegroundColor DarkGray
                        }
                    }
                    elseif ($noCtrlAlt -and $keyInfo.Key -eq [ConsoleKey]::Q) {
                        $stopRequested = $true
                        break
                    }
                }
            }
            catch {
                # Non-interactive host; ignore key polling
            }
            if ($stopRequested) { break }

            if (-not $paused) {
                $seq = [PoeCopyClipboardV2]::GetClipboardSequenceNumber()
                if ($seq -ne $lastSeq) {
                    $read = [PoeCopyClipboardV2]::ReadClipboardText()
                    if ($read.Ok) {
                        $lastSeq = $read.Seq
                        $clip = $read.Text

                        if ($clip -is [string] -and (Test-PoeItemBlock -Text $clip)) {
                            $normalized = $clip.TrimStart([char]0xFEFF).Trim() -replace "\r?\n", "`r`n"
                            $lines = $normalized -split "`r`n"
                            $itemName = if ($lines.Count -ge 4 -and $lines[3] -ne '--------') {
                                "$($lines[2]) ($($lines[3]))"
                            }
                            elseif ($lines.Count -ge 3) {
                                $lines[2]
                            }
                            else {
                                "Unknown Item"
                            }

                            if ($NoDuplicates -and $seen.Contains($normalized)) {
                                Write-Host "[Skipped] Duplicate: $itemName" -ForegroundColor DarkGray
                                if (-not $saveToFile -and $combined) {
                                    if ([PoeCopyClipboardV2]::SetClipboardText($combined, 5, 40)) {
                                        $lastSeq = [PoeCopyClipboardV2]::GetClipboardSequenceNumber()
                                        $lastWrittenSeq = $lastSeq
                                    }
                                    else {
                                        Write-Host "[Warn] Clipboard busy; press R to restore" -ForegroundColor DarkYellow
                                    }
                                }
                                continue
                            }

                            if ($saveToFile) {
                                if (-not (Add-ItemToFile -Path $outPath -ItemText $normalized)) {
                                    Write-Host "[Warn] File busy; could not save $itemName (copy again to retry)" -ForegroundColor DarkYellow
                                    continue
                                }
                                if ($NoDuplicates) {
                                    [void]$seen.Add($normalized)
                                }
                            }
                            else {
                                $items.Add($normalized)
                                if ($NoDuplicates) {
                                    [void]$seen.Add($normalized)
                                }
                                $combined = $items -join "`r`n`r`n"
                                if ([PoeCopyClipboardV2]::SetClipboardText($combined, 5, 40)) {
                                    $lastSeq = [PoeCopyClipboardV2]::GetClipboardSequenceNumber()
                                    $lastWrittenSeq = $lastSeq
                                }
                                else {
                                    Write-Host "[Warn] Clipboard busy; item kept in memory (press R to restore)" -ForegroundColor DarkYellow
                                }
                            }

                            $count++
                            Write-Host "[$count] Saved: $itemName" -ForegroundColor Green
                        }
                    }
                }
            }
            Start-Sleep -Milliseconds 100
        }
    }
    finally {
        if ($saveToFile) {
            [PoeCopyClipboardV2]::WriteColored("`nStopped. Saved $count item(s) to $outPath", [ConsoleColor]::Yellow)
        }
        else {
            $restoredSuffix = ""
            if ($combined -and ([PoeCopyClipboardV2]::GetClipboardSequenceNumber() -ne $lastWrittenSeq)) {
                if ([PoeCopyClipboardV2]::SetClipboardText($combined, 5, 40)) {
                    $restoredSuffix = " (restored clipboard)"
                }
            }
            [PoeCopyClipboardV2]::WriteColored("`nStopped. Copied $count item(s) to clipboard$restoredSuffix", [ConsoleColor]::Yellow)
        }
    }
}

Set-Alias -Name poecopy -Value Watch-PoeCopy

