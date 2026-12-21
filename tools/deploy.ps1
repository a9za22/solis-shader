param(
    [switch]$VerifyOnly,
    [string[]]$Targets = @()
)

$ErrorActionPreference = "Stop"
$SourceDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

$RawTargets = @()
if ($Targets.Count -gt 0) {
    $RawTargets = $Targets | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
} elseif (-not [string]::IsNullOrWhiteSpace($env:SOLIS_MC_PROFILES)) {
    $RawTargets = $env:SOLIS_MC_PROFILES -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
}

if ($RawTargets.Count -eq 0) {
    Write-Host "[INFO] No Minecraft instance paths configured."
    Write-Host "Usage: pwsh -File .\tools\deploy.ps1 -Targets '<mc-profile-dir>'"
    Write-Host "   or: `$env:SOLIS_MC_PROFILES = '<profile1>;<profile2>'"
    exit 0
}

$ResolvedTargets = foreach ($entry in $RawTargets) {
    $trimmed = $entry.TrimEnd('\', '/')
    if ($trimmed -match '[\\/]shaderpacks[\\/]SolisShader$') {
        $trimmed
    } else {
        Join-Path $trimmed "shaderpacks\SolisShader"
    }
}

if (-not (Test-Path "$SourceDir\shaders\shaders.properties")) {
    throw "Source shader directory invalid: $SourceDir"
}

foreach ($Target in $ResolvedTargets) {
    $Parent = Split-Path -Parent $Target
    if (-not (Test-Path $Parent)) {
        Write-Warning "Skipping missing shaderpacks directory: $Parent"
        continue
    }

    if ($VerifyOnly) {
        if (Test-Path $Target) {
            $item = Get-Item $Target -Force
            $linkTarget = $item.Target
            Write-Host "[OK] $Target -> $linkTarget (LinkType=$($item.LinkType))"
        } else {
            throw "[FAIL] Junction missing: $Target"
        }
        continue
    }

    if (Test-Path $Target) {
        $item = Get-Item $Target -Force
        if ($item.LinkType -eq "Junction" -and ($item.Target -contains $SourceDir -or $item.Target -eq $SourceDir)) {
            Write-Host "[OK] Junction already active: $Target -> $SourceDir"
            continue
        }
        Remove-Item -Path $Target -Force -Recurse
    }

    New-Item -ItemType Junction -Path $Target -Target $SourceDir | Out-Null
    Write-Host "[CREATED] Junction: $Target -> $SourceDir"
}
