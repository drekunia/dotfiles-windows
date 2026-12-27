function Watch-PoeCopy {
    [CmdletBinding()]
    param (
        [Parameter(Position = 0)]
        [string]$Name,

        [string]$OutDir = "$HOME\Desktop",

        [switch]$File,

        [switch]$Clear,

        [switch]$AllowDuplicates
    )

    $saveToFile = $File -or
        $PSBoundParameters.ContainsKey("Name") -or
        $PSBoundParameters.ContainsKey("OutDir") -or
        $PSBoundParameters.ContainsKey("Clear")

    $seen = [System.Collections.Generic.HashSet[string]]::new()

    if ($saveToFile) {
        $fileName = if ($Name) { $Name } else { "stash" }
        $outPath = Join-Path $OutDir "poe_$fileName.txt"

        if ($Clear -and (Test-Path $outPath)) {
            Clear-Content -Path $outPath
        }
        elseif (Test-Path $outPath) {
            $existing = Get-Content -Path $outPath -Raw -Encoding UTF8
            if ($existing) {
                $existing = $existing.TrimStart([char]0xFEFF)
                foreach ($chunk in ($existing -split '(?m)(?=^Item Class:)')) {
                    $normalizedExisting = $chunk.Trim() -replace "\r?\n", "`n"
                    if ($normalizedExisting.StartsWith("Item Class:")) {
                        [void]$seen.Add($normalizedExisting)
                    }
                }
            }
        }
    }

    $items = [System.Collections.Generic.List[string]]::new()
    $combined = ""
    $lastClipboard = Get-Clipboard -Raw
    $count = 0

    $target = if ($saveToFile) { $outPath } else { "clipboard" }
    $loadedInfo = if ($saveToFile -and $seen.Count -gt 0) { " (loaded $($seen.Count) existing)" } else { "" }
    Write-Host "Watching clipboard -> $target$loadedInfo (Ctrl+C to stop)" -ForegroundColor Cyan

    try {
        while ($true) {
            $clip = Get-Clipboard -Raw
            if ($clip -is [string] -and $clip -ne $lastClipboard -and $clip.StartsWith("Item Class:")) {
                $normalized = $clip.Trim() -replace "\r?\n", "`n"
                $lines = $clip -split "`r?`n"
                $itemName = if ($lines.Count -ge 3) { $lines[2] } else { "Unknown Item" }

                if (-not $AllowDuplicates -and $seen.Contains($normalized)) {
                    Write-Host "[Skipped] Duplicate: $itemName" -ForegroundColor DarkGray
                    if (-not $saveToFile -and $combined) {
                        Set-Clipboard -Value $combined
                        $lastClipboard = Get-Clipboard -Raw
                    }
                    else {
                        $lastClipboard = $clip
                    }
                }
                else {
                    [void]$seen.Add($normalized)
                    $trimmed = $clip.TrimEnd()

                    if ($saveToFile) {
                        Add-Content -Path $outPath -Value ($trimmed + "`n`n") -Encoding UTF8
                        $lastClipboard = $clip
                    }
                    else {
                        $items.Add($trimmed)
                        $combined = $items -join "`r`n`r`n"
                        Set-Clipboard -Value $combined
                        $lastClipboard = Get-Clipboard -Raw
                    }

                    $count++
                    Write-Host "[$count] Saved: $itemName" -ForegroundColor Green
                }
            }
            Start-Sleep -Milliseconds 150
        }
    }
    finally {
        if ($saveToFile) {
            Write-Host "`nStopped. Saved $count item(s) to $outPath" -ForegroundColor Yellow
        }
        else {
            Write-Host "`nStopped. Copied $count item(s) to clipboard" -ForegroundColor Yellow
        }
    }
}

Set-Alias -Name poecopy -Value Watch-PoeCopy

