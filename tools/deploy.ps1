param(
    [switch]$VerifyOnly
)

$ErrorActionPreference = "Stop"
$SourceDir = "D:\mc-shaders\SolisShader"
$Targets = @(
    "E:\mc\profiles\XPlus PerioTable v7.3.7\shaderpacks\SolisShader",
    "E:\mc\profiles\乌托邦探险之旅3.5.2\shaderpacks\SolisShader"
)

if (-not (Test-Path "$SourceDir\shaders\shaders.properties")) {
    throw "Source shader directory invalid: $SourceDir"
}

foreach ($Target in $Targets) {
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
