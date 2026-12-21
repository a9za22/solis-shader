param(
    [string[]]$Profiles = @()
)

$ErrorActionPreference = "Stop"

$RawProfiles = @()
if ($Profiles.Count -gt 0) {
    $RawProfiles = $Profiles | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
} elseif (-not [string]::IsNullOrWhiteSpace($env:SOLIS_MC_PROFILES)) {
    $RawProfiles = $env:SOLIS_MC_PROFILES -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
}

if ($RawProfiles.Count -eq 0) {
    Write-Host "[INFO] No Minecraft instance paths configured."
    Write-Host "Usage: pwsh -File .\tools\check_iris_log.ps1 -Profiles '<mc-profile-dir>'"
    Write-Host "   or: `$env:SOLIS_MC_PROFILES = '<profile1>;<profile2>'"
    exit 0
}

$Logs = foreach ($entry in $RawProfiles) {
    $trimmed = $entry.TrimEnd('\', '/')
    if ($trimmed.EndsWith(".log", [StringComparison]::OrdinalIgnoreCase)) {
        @{ Name = (Split-Path -Leaf (Split-Path -Parent (Split-Path -Parent $trimmed))); Path = $trimmed }
    } else {
        @{ Name = (Split-Path -Leaf $trimmed); Path = (Join-Path $trimmed "logs\latest.log") }
    }
}

$CompileErrPattern = "failed to compile|failed to link|Failed to create shader rendering pipeline|Program .* failed|ShaderCompileException|Error compiling|Error linking"
$FoundErrors = 0

foreach ($Log in $Logs) {
    Write-Host "=== $($Log.Name) ==="
    if (-not (Test-Path $Log.Path)) {
        Write-Host "  (latest.log not found - launch game once to generate)"
        continue
    }
    $SolisMention = Select-String -Path $Log.Path -Pattern "SolisShader" -CaseSensitive:$false
    if (-not $SolisMention) {
        Write-Host "  [INFO] SolisShader has not been loaded in this latest.log session yet."
        continue
    }
    $StartLine = ($SolisMention | Select-Object -Last 1).LineNumber
    $Lines = Get-Content -Path $Log.Path
    $Relevant = for ($i = $StartLine - 1; $i -lt $Lines.Count; $i++) {
        if ($Lines[$i] -match $CompileErrPattern) {
            [PSCustomObject]@{ LineNumber = $i + 1; Line = $Lines[$i] }
        }
    }
    if (-not $Relevant) {
        Write-Host "  [OK] SolisShader loaded at L$StartLine with 0 GLSL compile/link errors."
    } else {
        foreach ($h in $Relevant | Select-Object -First 30) {
            Write-Host "  [ERR] L$($h.LineNumber): $($h.Line)"
            $FoundErrors++
        }
    }
}

if ($FoundErrors -gt 0) {
    Write-Error "Detected $FoundErrors SolisShader GLSL compile/link error line(s)."
    exit 1
}
Write-Host "Iris log check completed cleanly."
