function Watch-PoeCopy {
    [CmdletBinding()]
    param (
        [Parameter(Position = 0)]
        [string]$Name,

        [string]$OutDir = "$HOME\Desktop",

        [switch]$File,

        [switch]$Clear
    )

    $saveToFile = $File -or
        $PSBoundParameters.ContainsKey("Name") -or
        $PSBoundParameters.ContainsKey("OutDir") -or
        $PSBoundParameters.ContainsKey("Clear")

    if ($saveToFile) {
        $fileName = if ($Name) { $Name } else { "stash" }
        $outPath = Join-Path $OutDir "poe_$fileName.txt"

        if ($Clear -and (Test-Path $outPath)) {
            Clear-Content -Path $outPath
        }
    }

    $items = [System.Collections.Generic.List[string]]::new()
    $combined = ""
    $lastClipboard = Get-Clipboard -Raw
    $lastItem = ""
    $count = 0

    $target = if ($saveToFile) { $outPath } else { "clipboard" }
    Write-Host "Watching clipboard -> $target (Ctrl+C to stop)" -ForegroundColor Cyan

    try {
        while ($true) {
            $clip = Get-Clipboard -Raw
            if ($clip -is [string] -and $clip -ne $lastClipboard -and $clip.StartsWith("Item Class:")) {
                if ($clip -eq $lastItem) {
                    if (-not $saveToFile -and $combined) {
                        Set-Clipboard -Value $combined
                        $lastClipboard = Get-Clipboard -Raw
                    }
                }
                else {
                    $lastItem = $clip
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

                    $lines = $clip -split "`r?`n"
                    $itemName = if ($lines.Count -ge 3) { $lines[2] } else { "Unknown Item" }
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

