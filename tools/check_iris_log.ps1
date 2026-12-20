$ErrorActionPreference = "Stop"
$Logs = @(
    @{ Name = "XPlus (MC 26.3 / Iris 1.12.3)"; Path = "E:\mc\profiles\XPlus PerioTable v7.3.7\logs\latest.log" },
    @{ Name = "Utopia (MC 1.20.1 / Iris 1.7.6)"; Path = "E:\mc\profiles\乌托邦探险之旅3.5.2\logs\latest.log" }
)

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
