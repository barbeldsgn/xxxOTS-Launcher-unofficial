<#
.SYNOPSIS
  Local Windows build script for XXXOTS Launcher (Tauri v2).
  Outputs portable WINDOWS-Launcher\dist-windows\XXXOTS-Launcher.exe ready to place inside your XXXOTS\ folder.
  Canonical launcher icon source: MACOS-Launcher\_mac_launcher_src\assets\icon_launcher.png
#>

$ErrorActionPreference = "Stop"

$windowsRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$iconSource = Join-Path $windowsRoot "..\MACOS-Launcher\_mac_launcher_src\assets\icon_launcher.png"
$iconTarget = Join-Path $windowsRoot "src-tauri\icons\icon.ico"

Push-Location $windowsRoot
try {
  if (-not (Test-Path $iconTarget) -and (Test-Path $iconSource)) {
    Write-Host "==> Generating Tauri Windows icon bundle from MACOS-Launcher icon_launcher.png..." -ForegroundColor Cyan
    npx --yes @tauri-apps/cli@^2 icon "$iconSource"
  }

  Write-Host "==> Installing npm dependencies in WINDOWS-Launcher/..." -ForegroundColor Cyan
  npm install

  Write-Host "==> Compiling Vite frontend + Tauri v2 Rust Windows binary..." -ForegroundColor Cyan
  npx --yes @tauri-apps/cli@^2 build --bundles nsis

  $outDir = Join-Path $windowsRoot "dist-windows"
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null

  $portableSrc = Join-Path $windowsRoot "src-tauri\target\release\xxxots-launcher.exe"
  $portableDst = Join-Path $outDir "XXXOTS-Launcher.exe"
  Copy-Item $portableSrc $portableDst -Force

  Write-Host ""
  Write-Host "SUCCESS! Portable Windows launcher ready at:" -ForegroundColor Green
  Write-Host "  $portableDst" -ForegroundColor Yellow
  Write-Host "Place XXXOTS-Launcher.exe directly inside your XXXOTS\ folder." -ForegroundColor Gray
}
finally {
  Pop-Location
}
