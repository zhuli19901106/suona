# 在未开启 Windows 开发者模式（无 symlink 权限）的机器上，
# 用目录联接（junction）代替 Flutter 需要的插件软链接。
# 用法：powershell -ExecutionPolicy Bypass -File scripts/fix_windows_plugin_junctions.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$depsFile = Join-Path $root '.flutter-plugins-dependencies'
if (-not (Test-Path $depsFile)) {
    Write-Host 'Missing .flutter-plugins-dependencies. Run "flutter pub get" first.'
    exit 1
}
$deps = Get-Content -Raw -Encoding UTF8 $depsFile | ConvertFrom-Json
$linksDir = Join-Path $root 'windows\flutter\ephemeral\.plugin_symlinks'
New-Item -ItemType Directory -Force $linksDir | Out-Null
$wanted = @{}
foreach ($p in $deps.plugins.windows) {
    $wanted[$p.name] = $p.path
}
# remove stale junctions that are no longer plugins
Get-ChildItem $linksDir -Force | ForEach-Object {
    if (-not $wanted.ContainsKey($_.Name)) {
        # Remove-Item on a junction only removes the link, but be safe with cmd rmdir
        cmd /c rmdir "`"$($_.FullName)`"" | Out-Null
    }
}
$created = 0
foreach ($name in $wanted.Keys) {
    $dest = Join-Path $linksDir $name
    $target = $wanted[$name]
    if (Test-Path $dest) { continue }
    New-Item -ItemType Junction -Path $dest -Target $target | Out-Null
    $created++
}
Write-Host "Plugin junctions ready: $($wanted.Count) total, $created created -> $linksDir"
