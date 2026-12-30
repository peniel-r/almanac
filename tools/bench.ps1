<#
.SYNOPSIS
    Measures the release version and fails if it is over a budget of budgets.json. Shows windows for about a minute, but
    never takes the focus.
#>
param([Parameter(Mandatory)] [string] $Exe)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$budgets = Get-Content "$root/budgets.json" -Raw | ConvertFrom-Json
$Exe = (Resolve-Path $Exe).Path
$folder = "$root/build/bench"
Remove-Item $folder -Recurse -Force -ErrorAction Ignore
New-Item -ItemType Directory -Force "$folder/many" | Out-Null
Copy-Item "$root/examples/data" "$folder/data" -Recurse
Set-Content "$folder/many/events.jsonl" (0..9999 | ForEach-Object {
    $day = (Get-Date '2016-01-01').AddDays($_ * 7919 % 7300).ToString('yyyy-MM-dd')
    '{{"id":"b{0:d5}","title":"Entry {0}","start":"{1}T{2:d2}:00","end":"{1}T{2:d2}:45","place":"Room {3}","v":{{"desk":1}}}}' -f $_, $day, (7 + $_ % 14), ($_ % 9)
})

function Measure-Program([string] $Data) {
    $out = "$folder/out.txt"
    $process = Start-Process $Exe '--hidden', '--bench', '--folder', "`"$folder/$Data`"" -PassThru -Wait -RedirectStandardOutput $out
    if ($process.ExitCode -ne 0) { throw "The program ended with $($process.ExitCode)." }
    Get-Content $out -Raw | ConvertFrom-Json
}
function Get-Median($Values) { ($Values | Sort-Object)[[int][Math]::Floor(@($Values).Count / 2)] }

$usual = 1..5 | ForEach-Object { Measure-Program 'data' }
Measure-Program 'many' | Out-Null # The first time, each line gets its checksum
$many = 1..3 | ForEach-Object { Measure-Program 'many' }

# Idle: just open. Long enough to include the line of the current time moving on
$process = Start-Process $Exe '--hidden', '--folder', "`"$folder/data`"" -PassThru
try {
    Start-Sleep 5
    $process.Refresh()
    if ($process.HasExited) { throw 'The program ended by itself.' }
    $memory = $process.PrivateMemorySize64 / 1MB
    $cpu = $process.TotalProcessorTime.TotalSeconds
    $clock = [Diagnostics.Stopwatch]::StartNew()
    Start-Sleep 30
    $process.Refresh()
    $idle = ($process.TotalProcessorTime.TotalSeconds - $cpu) / $clock.Elapsed.TotalSeconds * 100
} finally {
    if (-not $process.HasExited) { $process.Kill() }
}

$measured = [ordered]@{
    private_mb             = $memory
    idle_percent_of_a_core = $idle
    start_ms               = Get-Median $usual.start_ms
    frame_ms               = Get-Median $usual.frame_ms
    read_10000_ms          = Get-Median $many.read_ms
    program_mb             = (Get-Item $Exe).Length / 1MB
}
$over = @()
foreach ($name in $measured.Keys) {
    $is_over = $measured[$name] -gt $budgets.$name
    if ($is_over) { $over += $name }
    '{0,-24}{1,10:n2}  of {2,6}  {3}' -f $name, $measured[$name], $budgets.$name, ($is_over ? 'OVER' : 'ok') | Out-Host
}
'{0,-24}{1,10:n2}  (no budget: the slowest frame, two weeks at once)' -f 'worst_frame_ms', (Get-Median $usual.worst_frame_ms) | Out-Host
$measured | ConvertTo-Json | Set-Content "$root/build/bench.json"
if ($over) { throw "Over budget: $($over -join ', ')" }
