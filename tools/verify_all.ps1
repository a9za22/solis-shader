$ErrorActionPreference = "Stop"
$Tools = "D:\mc-shaders\SolisShader\tools"

Get-ChildItem "$Tools\*.ps1" | ForEach-Object {
    $b = [IO.File]::ReadAllBytes($_.FullName)
    if (-not ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF)) {
        [IO.File]::WriteAllBytes($_.FullName, [byte[]](0xEF,0xBB,0xBF) + $b)
    }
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

Write-Host "=== 4. Deploy Dual-Instance Junctions ==="
& "$Tools\deploy.ps1"
& "$Tools\deploy.ps1" -VerifyOnly

Write-Host "=== 5. Package Release ZIP ==="
& "$Tools\pack.ps1" -Version 1.0.0

Write-Host "=== 6. Check Iris Log Tool ==="
& "$Tools\check_iris_log.ps1"
