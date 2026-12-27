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

    if (-not ("PoeCopyClipboard" -as [type])) {
        Add-Type -TypeDefinition '
            using System;
            using System.Runtime.InteropServices;
            using System.Threading;

            public static class PoeCopyClipboard {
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

    function Write-ItemsToFile {
        param(
            [string]$Path,
            [System.Collections.Generic.List[string]]$AllItems
        )

        $utf8 = [System.Text.UTF8Encoding]::new($false)
        $content = if ($AllItems.Count -gt 0) {
            ($AllItems -join "`r`n`r`n") + "`r`n`r`n"
        }
        else {
            ""
        }

        for ($i = 0; $i -lt 5; $i++) {
            try {
                [System.IO.File]::WriteAllText($Path, $content, $utf8)
                return $true
            }
            catch {
                [System.Threading.Thread]::Sleep(80)
            }
        }

        return $false
    }

    function Get-ItemKey {
        param([string]$Text)

        $inv = [System.Globalization.CultureInfo]::InvariantCulture
        $rawSections = ($Text.Trim() -replace "\r?\n", "`n") -split "(?m)^--------\s*$"

        $normalizedSections = for ($s = 0; $s -lt $rawSections.Count; $s++) {
            $lines = $rawSections[$s] -split "`n"
            $mergedOrder = [System.Collections.Generic.List[string]]::new()
            $numericGroups = @{}
            $plainLines = [System.Collections.Generic.List[string]]::new()

            foreach ($rawLine in $lines) {
                $line = $rawLine.Trim()
                if (-not $line) { continue }
                if ($line -match '^\{.*\}$') { continue }

                $clean = $line -replace '(?<=\d)\([+-]?\d+(?:\.\d+)?[-\u2013\u2014][+-]?\d+(?:\.\d+)?\)', ''
                $clean = ($clean -replace '\s*\(unscalable\)', '').Trim()
                if (-not $clean) { continue }

                if ($s -eq 0) {
                    $plainLines.Add($clean)
                    continue
                }

                $numMatches = [regex]::Matches($clean, '[+-]?\d+(?:\.\d+)?')
                if ($numMatches.Count -gt 0) {
                    $template = [regex]::Replace($clean, '[+-]?\d+(?:\.\d+)?', '<<N>>')
                    $nums = @(foreach ($m in $numMatches) {
                        [decimal]::Parse($m.Value, $inv)
                    })

                    if ($numericGroups.ContainsKey($template)) {
                        $existingNums = $numericGroups[$template]
                        for ($i = 0; $i -lt $existingNums.Count; $i++) {
                            $existingNums[$i] += $nums[$i]
                        }
                    }
                    else {
                        $numericGroups[$template] = $nums
                        $mergedOrder.Add($template)
                    }
                }
                else {
                    $plainLines.Add($clean)
                }
            }

            if ($s -eq 0) {
                ($plainLines -join "`n")
            }
            else {
                $sectionOut = [System.Collections.Generic.List[string]]::new()
                foreach ($tpl in $mergedOrder) {
                    $vals = $numericGroups[$tpl] | ForEach-Object { $_.ToString("0.####", $inv) }
                    $sectionOut.Add("$tpl|$($vals -join ',')")
                }
                foreach ($pl in $plainLines) {
                    $sectionOut.Add($pl)
                }
                (($sectionOut | Sort-Object) -join "`n")
            }
        }

        return (($normalizedSections | Where-Object { $_ }) -join "`n---`n")
    }

    function Test-HasAdvancedInfo {
        param([string]$Text)
        return $Text -match '(?m)^\s*\{.*\}\s*$'
    }

    $saveToFile = $File -or
        $PSBoundParameters.ContainsKey("Name") -or
        $PSBoundParameters.ContainsKey("OutDir") -or
        $PSBoundParameters.ContainsKey("Clear")

    $items = [System.Collections.Generic.List[string]]::new()
    $seenIndices = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.List[int]]]::new()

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

        if (-not $OutDir) {
            $OutDir = Join-Path $HOME "Desktop"
        }
        $OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
        if (-not (Test-Path -Path $OutDir)) {
            New-Item -ItemType Directory -Path $OutDir -Force | Out-Null
        }

        $outPath = Join-Path $OutDir "poe_$fileName.txt"

        if ($Clear -and (Test-Path $outPath)) {
            if (-not (Write-ItemsToFile -Path $outPath -AllItems ([System.Collections.Generic.List[string]]::new()))) {
                Write-Error "Could not clear '$outPath' (file is locked by another process)."
                return
            }
        }
        elseif ($NoDuplicates -and (Test-Path $outPath)) {
            $existing = Read-FileSafe -Path $outPath
            if ($null -eq $existing) {
                Write-Error "Could not read '$outPath' (file is locked by another process)."
                return
            }
            foreach ($normalizedExisting in @(Split-PoeFileItems -RawText $existing)) {
                $items.Add($normalizedExisting)
                $idx = $items.Count - 1
                $key = Get-ItemKey -Text $normalizedExisting

                if (-not $seenIndices.ContainsKey($key)) {
                    $seenIndices[$key] = [System.Collections.Generic.List[int]]::new()
                }
                $seenIndices[$key].Add($idx)
            }
        }
    }

    $combined = ""
    $lastSeq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
    $lastWrittenSeq = $lastSeq
    $count = 0
    $updatedCount = 0
    $paused = $false
    $stopRequested = $false

    $target = if ($saveToFile) { $outPath } else { "clipboard" }
    $modeInfo = if ($NoDuplicates) {
        if ($saveToFile -and $seenIndices.Count -gt 0) {
            if ($items.Count -ne $seenIndices.Count) {
                " [no-duplicates, loaded $($seenIndices.Count) unique / $($items.Count) total]"
            }
            else {
                " [no-duplicates, loaded $($seenIndices.Count) existing]"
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
                            $lastSeq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
                            Write-Host "[Resumed] Watching clipboard..." -ForegroundColor Cyan
                        }
                    }
                    elseif ($noCtrlAlt -and $keyInfo.Key -eq [ConsoleKey]::R -and -not $saveToFile) {
                        if ($combined) {
                            if ([PoeCopyClipboard]::SetClipboardText($combined, 5, 40)) {
                                $lastSeq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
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
                $seq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
                if ($seq -ne $lastSeq) {
                    $clipReadOk = $false
                    try {
                        $clip = Get-Clipboard -Raw -ErrorAction Stop
                        $clipReadOk = $true
                    }
                    catch {
                        # Clipboard temporarily locked; retry on next tick
                    }

                    if ($clipReadOk) {
                        $lastSeq = $seq

                        if ($clip -is [string] -and (Test-PoeItemBlock -Text $clip)) {
                            $normalized = $clip.TrimStart([char]0xFEFF).Trim() -replace "\r?\n", "`r`n"
                            $lines = $normalized -split "`r`n"
                            $itemName = if ($lines.Count -ge 3) { $lines[2] } else { "Unknown Item" }

                            if ($NoDuplicates) {
                                $itemKey = Get-ItemKey -Text $normalized

                                if ($seenIndices.ContainsKey($itemKey)) {
                                    $indices = $seenIndices[$itemKey]
                                    $toUpgrade = [System.Collections.Generic.List[int]]::new()

                                    if (Test-HasAdvancedInfo -Text $normalized) {
                                        foreach ($existingIdx in $indices) {
                                            if (-not (Test-HasAdvancedInfo -Text $items[$existingIdx])) {
                                                $toUpgrade.Add($existingIdx)
                                            }
                                        }
                                    }

                                    if ($toUpgrade.Count -gt 0) {
                                        $backups = @{}
                                        foreach ($existingIdx in $toUpgrade) {
                                            $backups[$existingIdx] = $items[$existingIdx]
                                            $items[$existingIdx] = $normalized
                                        }

                                        if ($saveToFile) {
                                            if (-not (Write-ItemsToFile -Path $outPath -AllItems $items)) {
                                                foreach ($existingIdx in $toUpgrade) {
                                                    $items[$existingIdx] = $backups[$existingIdx]
                                                }
                                                Write-Host "[Warn] File busy; could not save upgrade for $itemName (copy again to retry)" -ForegroundColor DarkYellow
                                                continue
                                            }
                                        }
                                        else {
                                            $combined = $items -join "`r`n`r`n"
                                            if ([PoeCopyClipboard]::SetClipboardText($combined, 5, 40)) {
                                                $lastSeq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
                                                $lastWrittenSeq = $lastSeq
                                            }
                                            else {
                                                Write-Host "[Warn] Clipboard busy; upgrade kept in memory (press R to restore)" -ForegroundColor DarkYellow
                                            }
                                        }

                                        $updatedCount++
                                        Write-Host "[Updated] Upgraded with mod details: $itemName" -ForegroundColor DarkCyan
                                    }
                                    else {
                                        Write-Host "[Skipped] Duplicate: $itemName" -ForegroundColor DarkGray
                                        if (-not $saveToFile -and $combined) {
                                            if ([PoeCopyClipboard]::SetClipboardText($combined, 5, 40)) {
                                                $lastSeq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
                                                $lastWrittenSeq = $lastSeq
                                            }
                                        }
                                    }
                                    continue
                                }
                            }

                            if ($saveToFile) {
                                if (-not (Add-ItemToFile -Path $outPath -ItemText $normalized)) {
                                    Write-Host "[Warn] File busy; could not save $itemName (copy again to retry)" -ForegroundColor DarkYellow
                                    continue
                                }
                                if ($NoDuplicates) {
                                    $items.Add($normalized)
                                    $newList = [System.Collections.Generic.List[int]]::new()
                                    $newList.Add($items.Count - 1)
                                    $seenIndices[$itemKey] = $newList
                                }
                            }
                            else {
                                $items.Add($normalized)
                                if ($NoDuplicates) {
                                    $newList = [System.Collections.Generic.List[int]]::new()
                                    $newList.Add($items.Count - 1)
                                    $seenIndices[$itemKey] = $newList
                                }
                                $combined = $items -join "`r`n`r`n"
                                if ([PoeCopyClipboard]::SetClipboardText($combined, 5, 40)) {
                                    $lastSeq = [PoeCopyClipboard]::GetClipboardSequenceNumber()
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
            Start-Sleep -Milliseconds 150
        }
    }
    finally {
        $updateSuffix = if ($updatedCount -gt 0) { " (updated $updatedCount)" } else { "" }
        if ($saveToFile) {
            [PoeCopyClipboard]::WriteColored("`nStopped. Saved $count item(s)$updateSuffix to $outPath", [ConsoleColor]::Yellow)
        }
        else {
            $restoredSuffix = ""
            if ($combined -and ([PoeCopyClipboard]::GetClipboardSequenceNumber() -ne $lastWrittenSeq)) {
                if ([PoeCopyClipboard]::SetClipboardText($combined, 5, 40)) {
                    $restoredSuffix = " (restored clipboard)"
                }
            }
            [PoeCopyClipboard]::WriteColored("`nStopped. Copied $count item(s)$updateSuffix to clipboard$restoredSuffix", [ConsoleColor]::Yellow)
        }
    }
}

Set-Alias -Name poecopy -Value Watch-PoeCopy

