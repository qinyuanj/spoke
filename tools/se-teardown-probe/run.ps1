#Requires -Version 7
<#
.SYNOPSIS
  Drive the SE teardown probe through editor-cli.

.DESCRIPTION
  -Arm  : start a playtest, inject the given round's probe, and print the session id.
  -Stop : stop the playtest the arm phase started, then read the markers back.

  See docs/research/se-teardown-probe-evidence.md for what each round answers.
#>
[CmdletBinding()]
param(
  [ValidateSet(1, 2, 3)]
  [int] $Round = 1,

  [switch] $Arm,
  [switch] $Stop,

  [string] $Session,

  [string] $EditorInstance,

  [string] $Cli = (Join-Path $env:USERPROFILE '.eggitor\cli\editor-cli.exe')
)

$ErrorActionPreference = 'Stop'
$ProbeDir = $PSScriptRoot

function Invoke-Cli {
  param([string[]] $Arguments)
  $common = @('--json')
  if ($EditorInstance) { $common += @('--editor-instance', $EditorInstance) }
  $output = & $Cli @Arguments @common 2>&1 | Out-String
  if ($LASTEXITCODE -ne 0) { throw "editor-cli failed (exit $LASTEXITCODE): $output" }
  return ($output | ConvertFrom-Json)
}

if (-not (Test-Path $Cli)) { throw "editor-cli not found: $Cli" }

$probeFile = switch ($Round) {
  1 { 'probe.lua' }
  2 { 'probe2.lua' }
  3 { 'probe3_arm.lua' }
}

if ($Arm) {
  $start = Invoke-Cli @('play', 'start', '--wait-ready')
  $session = $start.playtest_id
  Write-Host "playtest started: $session"

  foreach ($platform in @('server', 'client')) {
    $probe = Join-Path $ProbeDir $(if ($Round -eq 3) { 'probe3_arm.lua' } else { $probeFile })
    $result = Invoke-Cli @('exec', '--platform', $platform, '--file', $probe)
    Write-Host ("  {0}: {1} ({2})" -f $platform, $result.execution_mode, $result.message)
  }

  if ($Round -eq 3) {
    Start-Sleep -Seconds 4
    $result = Invoke-Cli @('exec', '--platform', 'server', '--file', (Join-Path $ProbeDir 'probe3_kill.lua'))
    Write-Host ("  kill: {0}" -f $result.execution_mode)
  }

  Write-Host "session=$session"
  return
}

if ($Stop) {
  if (-not $Session) { throw '-Stop needs -Session <id> from the -Arm phase' }
  Invoke-Cli @('play', 'stop') | Out-Null

  $deadline = (Get-Date).AddSeconds(30)
  while ((Get-Date) -lt $deadline) {
    $status = Invoke-Cli @('status')
    if ($status.edit_mode -and $status.editor_state -eq 'idle') { break }
    Start-Sleep -Milliseconds 500
  }

  foreach ($marker in @('\[WF-TD\]', '\[WF-TD2\]', '\[WF-TD3\]')) {
    $grep = Invoke-Cli @('log', 'grep', $marker, '--play-session', $Session, '--max-matches', '300')
    foreach ($match in $grep.matches) {
      Write-Output ('> ' + $match.lineNumber + ': ' + $match.text)
    }
    Write-Output ("  freshness={0} matchCount={1} errorCount={2}" -f $grep.freshness.status, $grep.summary.matchCount, $grep.summary.errorCount)
  }
  return
}

Get-Help $PSCommandPath
