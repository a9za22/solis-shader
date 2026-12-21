param(
    [string]$Version = "1.13.0"
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$DistDir = Join-Path $Root "dist"
$ZipPath = Join-Path $DistDir "SolisShader-v$Version.zip"

if (-not (Test-Path $DistDir)) {
    New-Item -ItemType Directory -Path $DistDir | Out-Null
}
if (Test-Path $ZipPath) {
    Remove-Item $ZipPath -Force
}

# Build clean POSIX forward-slash zip via Python zipfile (avoids Windows backslash zip bug)
$PyCode = @"
import os, zipfile
root = r'$Root'
zip_path = r'$ZipPath'
count = 0
with zipfile.ZipFile(zip_path, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
    for top in ['README.md', 'LICENSE']:
        p = os.path.join(root, top)
        if os.path.isfile(p):
            zf.write(p, top)
            count += 1
    shaders_root = os.path.join(root, 'shaders')
    for dirpath, _, filenames in os.walk(shaders_root):
        for fn in sorted(filenames):
            full = os.path.join(dirpath, fn)
            rel = os.path.relpath(full, root).replace('\\\\', '/')
            zf.write(full, rel)
            count += 1
print(f'Packed {count} files into {zip_path} ({os.path.getsize(zip_path)} bytes)')
"@

python -c $PyCode
if ($LASTEXITCODE -ne 0) {
    throw "Packaging failed."
}

# Verify forward slashes & shaders/shaders.properties presence
python -c "import zipfile; z=zipfile.ZipFile(r'$ZipPath'); names=z.namelist(); assert all('\\\\' not in n for n in names), 'Backslash found'; assert 'shaders/shaders.properties' in names, 'Missing shaders.properties'; print(f'Zip verified OK: {len(names)} entries, POSIX paths clean.')"
if ($LASTEXITCODE -ne 0) {
    throw "Zip verification failed."
}
