# Starts the Vite React dashboard for local development.
# Vite proxies /api requests to the Common Lisp API at http://127.0.0.1:8080.
$ErrorActionPreference = "Stop"

$projectRoot = Split-Path -Parent $PSScriptRoot
$frontendRoot = Join-Path $projectRoot "frontend"

Set-Location $frontendRoot
& npm.cmd run dev
