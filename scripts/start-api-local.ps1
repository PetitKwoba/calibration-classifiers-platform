# Starts the Common Lisp API for local development on Windows.
# The script prefers the portable SBCL runtime used by the test setup because
# the globally installed SBCL on some classroom machines has a mismatched core.
$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$logDir = Join-Path $projectRoot "output\logs"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$launcherLog = Join-Path $logDir "api-launcher.log"
Add-Content -Path $launcherLog -Value "Starting API launcher at $(Get-Date -Format o) from $projectRoot"

$portableRuntime = Join-Path $env:TEMP "sbcl-portable\PFiles\Steel Bank Common Lisp"
$portableSbcl = Join-Path $portableRuntime "sbcl.exe"
$installedSbcl = "sbcl"

if (Test-Path $portableSbcl) {
  $env:SBCL_HOME = $portableRuntime
  $sbcl = $portableSbcl
  Add-Content -Path $launcherLog -Value "Using portable SBCL: $sbcl"
} else {
  $sbcl = $installedSbcl
  Add-Content -Path $launcherLog -Value "Using PATH SBCL"
}

$quicklisp = Join-Path $env:TEMP "quicklisp-home\setup.lisp"
if (Test-Path $quicklisp) {
  $env:QUICKLISP_SETUP = $quicklisp
  Add-Content -Path $launcherLog -Value "Using Quicklisp setup: $quicklisp"
} else {
  Add-Content -Path $launcherLog -Value "Quicklisp setup not found at: $quicklisp"
}

# Keep ASDF compiled-file cache out of the locked user AppData location.
$cache = Join-Path $env:TEMP "cl-cache-calibration-platform"
New-Item -ItemType Directory -Force -Path $cache | Out-Null
$env:XDG_CACHE_HOME = $cache

# cl+ssl needs OpenSSL DLLs on Windows. Git for Windows usually provides them.
$gitDllPath = "C:\Program Files\Git\mingw64\bin"
if (Test-Path $gitDllPath) {
  $env:PATH = "$gitDllPath;$env:PATH"
}

$storage = Join-Path $projectRoot "output\platform-data"
New-Item -ItemType Directory -Force -Path $storage | Out-Null
$env:CALIBRATION_STORAGE = $storage
$env:PORT = if ($env:PORT) { $env:PORT } else { "8080" }
Add-Content -Path $launcherLog -Value "Storage: $storage"
Add-Content -Path $launcherLog -Value "Port: $env:PORT"

Set-Location $projectRoot
# SBCL/ASDF may write harmless warnings to stderr while continuing normally.
# Windows PowerShell 5 can convert native stderr into NativeCommandError even
# when the native process is healthy. Let cmd.exe own stdout/stderr redirection
# so PowerShell does not terminate the launcher on ASDF warnings.
$cmdLine = '"' + $sbcl + '" --script "scripts\run-server.lisp" >> "' + $launcherLog + '" 2>&1'
& cmd.exe /d /c $cmdLine
$serverExitCode = $LASTEXITCODE

Add-Content -Path $launcherLog -Value "SBCL exited with code $serverExitCode"
exit $serverExitCode
