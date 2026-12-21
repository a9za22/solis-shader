param(
    [string]$Version = "1.13.0",
    [string[]]$McProfiles = @()
)

$ErrorActionPreference = "Stop"
$Tools = $PSScriptRoot

Get-ChildItem "$Tools\*.ps1" | ForEach-Object {
    $b = [IO.File]::ReadAllBytes($_.FullName)
    if (-not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)) {
        [IO.File]::WriteAllBytes($_.FullName, [byte[]](0xEF,0xBB,0xBF) + $b)
    }
}

$ResolvedProfiles = @()
if ($McProfiles.Count -gt 0) {
    $ResolvedProfiles = $McProfiles | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
} elseif (-not [string]::IsNullOrWhiteSpace($env:SOLIS_MC_PROFILES)) {
    $ResolvedProfiles = $env:SOLIS_MC_PROFILES -split ';' | ForEach-Object { $_.Trim() } | Where-Object { $_ }
}

Write-Host "=== 1. Regenerate Wrappers ==="
python "$Tools\gen_wrappers.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 2. Static Validation ==="
python "$Tools\validate_shader.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 3. Real GPU OpenGL Compile & Link ==="
python "$Tools\glsl_compile_test.py"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

Write-Host "=== 4. Deploy Instance Junctions ==="
if ($ResolvedProfiles.Count -gt 0) {
    & "$Tools\deploy.ps1" -Targets $ResolvedProfiles
    & "$Tools\deploy.ps1" -Targets $ResolvedProfiles -VerifyOnly
} else {
    Write-Host "[INFO] Skipping junction deployment (set SOLIS_MC_PROFILES or pass -McProfiles to enable)."
}

Write-Host "=== 5. Package Release ZIP ==="
& "$Tools\pack.ps1" -Version $Version

Write-Host "=== 6. Check Iris Log Tool ==="
if ($ResolvedProfiles.Count -gt 0) {
    & "$Tools\check_iris_log.ps1" -Profiles $ResolvedProfiles
} else {
    Write-Host "[INFO] Skipping Iris log check (set SOLIS_MC_PROFILES or pass -McProfiles to enable)."
}
