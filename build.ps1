<#
.SYNOPSIS
    Build, test, package, install or publish Almanac. Needs C3 0.8.7 and the linker and SDK of Visual Studio's Build
    Tools. project.json describes the build.
.PARAMETER Task
    build    Compile build/almanac-debug.exe, with safety checks and debug information (default)
    run      build, and start it with the sample data of examples/data
    test     Run the tests, which also look for memory that was not freed
    asan     Run the tests with AddressSanitizer
    bench    Compile the release version and compare it with budgets.json. Shows a window for some seconds
    verify   Run the automated AppDesign UI checklist on the second display
    check    test, asan and bench: run this before a commit
    release  Write the zip and its SHA-256 to dist. Publishes nothing
    install  release, and copy it to %LOCALAPPDATA%\Programs\almanac with a Start menu entry
    publish  Publish the release on GitHub (prompts for version, or pass -ConfirmVersion when explicitly asked)
.PARAMETER Filter
    With test or asan: only the tests whose name contains this
.PARAMETER ConfirmVersion
    With publish: explicit version confirmation (must match project.json) for non-interactive runs
.EXAMPLE
    pwsh -File ./build.ps1 check
#>
[CmdletBinding()]
param(
    [ValidateSet('build', 'run', 'test', 'asan', 'bench', 'verify', 'check', 'release', 'install', 'publish')]
    [string] $Task = 'build',
    [string] $Filter,
    [string] $ConfirmVersion
)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
Set-Location $PSScriptRoot

$c3Version = '0.8.7'
if (-not (Get-Command c3c -ErrorAction Ignore) -or -not ((c3c --version) -match "Version:\s+$([regex]::Escape($c3Version))\b")) {
    throw "C3 $c3Version must be on PATH: scoop install c3, or https://github.com/c3lang/c3c/releases"
}
New-Item -ItemType Directory -Force build | Out-Null
$env:ASAN_OPTIONS = 'detect_odr_violation=0' # C3 needs this on Windows

function Invoke-C3([string[]] $Arguments) {
    & c3c @Arguments | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "c3c $Arguments failed ($LASTEXITCODE)." }
}
function Build-Resources { # The icon and the manifest, for the linker
    $sources = Get-Item assets/almanac.rc, assets/almanac.ico, assets/almanac.manifest
    $built = Get-Item build/almanac.res -ErrorAction Ignore
    if ($built -and -not ($sources | Where-Object LastWriteTime -gt $built.LastWriteTime)) { return }
    $rc = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\*\x64\rc.exe" | Sort-Object FullName | Select-Object -Last 1
    if (-not $rc) { throw 'rc.exe is missing: install the Windows SDK with the Build Tools of Visual Studio.' }
    & $rc.FullName /nologo /fo build/almanac.res assets/almanac.rc | Out-Host
    if ($LASTEXITCODE -ne 0) { throw 'The icon could not be compiled.' }
}
function Build-Program([string] $Target) {
    Build-Resources
    Invoke-C3 'build', $Target, '-z', "$PSScriptRoot/build/almanac.res"
}
function Test-Program([string] $Target) {
    Remove-Item "build/$Target/test-data" -Recurse -Force -ErrorAction Ignore # Its own: test and asan run at the same time
    New-Item -ItemType Directory -Force "build/$Target" | Out-Null
    Remove-Item "build/$Target/testrun.exe" -ErrorAction Ignore # So that an old one is never taken for a new one
    Invoke-C3 'build', $Target
    $arguments = @('--test-quiet')
    if ($Filter) { $arguments += '--test-filter', $Filter }
    Push-Location "build/$Target"
    try { & ./testrun.exe @arguments | Out-Host } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw "$Target failed ($LASTEXITCODE)." }
}

switch ($Task) {
    'build' { Build-Program 'debug' }
    'run' { Build-Program 'debug'; Start-Process ./build/almanac-debug.exe '--folder', "`"$PSScriptRoot\examples\data`"" }
    'test' { Test-Program 'tests' }
    'asan' { Test-Program 'asan' }
    'bench' { Build-Program 'release'; ./tools/bench.ps1 -Exe build/almanac.exe }
    'verify' { Build-Program 'debug'; ./tools/verify-ui.ps1 -Exe build/almanac-debug.exe }
    'check' {
        # They have folders of their own, so they compile at the same time. The measurement then has the PC for itself
        $script = $PSCommandPath
        $failed = 'test', 'asan' | ForEach-Object -ThrottleLimit 2 -Parallel {
            $output = pwsh -NoProfile -File $using:script $_ 2>&1 | Out-String
            $code = $LASTEXITCODE
            Write-Host "==> $_`n$output"
            if ($code -ne 0) { $_ }
        }
        if ($failed) { throw "Failed: $($failed -join ', ')" }
        Build-Program 'release'
        ./tools/bench.ps1 -Exe build/almanac.exe
        if (-not (git status --porcelain)) { Set-Content build/checked (git rev-parse HEAD) } # publish asks for it
        Write-Host '==> All checks passed' -ForegroundColor Green
    }
    { $_ -in 'release', 'install' } { Build-Program 'release'; ./tools/package.ps1 -Exe build/almanac.exe -Install:($Task -eq 'install') }
    'publish' { ./tools/publish.ps1 -ConfirmVersion $ConfirmVersion }
}
