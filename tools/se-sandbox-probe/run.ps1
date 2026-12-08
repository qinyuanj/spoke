#Requires -Version 7.0
<#
  [WF-PROBE] 驱动一次 SE 试玩会话，收集 probe.lua 的输出行。

  用法（PowerShell 7）：
    pwsh -File .\tools\se-sandbox-probe\run.ps1 -Map <地图 id 或地图名>

  做的事：在指定地图上启动（或复用）SE 编辑器；等编辑器到 editor/map/ready；等试玩就绪；
  把 probe.lua 提交到 server 运行时；按本轮 session 与实例日志检索 [WF-PROBE] 行；
  停止试玩；只有本脚本启动的编辑器实例才由本脚本关掉。
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [string]$Map,
  [string]$CliPath = (Join-Path $env:USERPROFILE '.eggitor\cli\editor-cli.exe'),
  [int]$ReadyTimeoutSeconds = 180,
  [int]$LogWaitSeconds = 10
)

$ErrorActionPreference = 'Stop'
$probePath = Join-Path $PSScriptRoot 'probe.lua'

function Invoke-EditorCli {
  param([string[]]$CliArgs)
  $lines = & $CliPath @CliArgs 2>&1
  $text = ($lines | ForEach-Object { "$_" }) -join "`n"
  [pscustomobject]@{ ExitCode = $LASTEXITCODE; Text = $text }
}

# CLI 会先打一行 warning 再打 JSON，所以从第一个 '{' 起截。
function ConvertFrom-CliJson {
  param([string]$Text)
  if (-not $Text) { return $null }
  $start = $Text.IndexOf('{')
  if ($start -lt 0) { return $null }
  try { $Text.Substring($start) | ConvertFrom-Json } catch { $null }
}

function Find-Instance {
  param([string]$MapRef)
  $result = Invoke-EditorCli @('editor-instances', 'list', '--json')
  if ($result.ExitCode -ne 0) { return $null }
  $parsed = ConvertFrom-CliJson $result.Text
  if (-not $parsed) { return $null }
  $parsed.instances |
    Where-Object { $_.status -eq 'alive' -and ($_.map_id -eq $MapRef -or $_.map_name -eq $MapRef) } |
    Select-Object -First 1
}

# start 的 ready 只是注册表层面的「进程已登记」，MCP 端口和图都还可能没就绪；
# 太早 play start 会拿到 -32601 method not found: run_playtest。
function Wait-ForEditorReady {
  param([string]$Port, [int]$TimeoutSeconds)
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  $last = $null
  while ((Get-Date) -lt $deadline) {
    $result = Invoke-EditorCli @('--timeout', '10', '--editor-instance', $Port, 'status', '--json')
    if ($result.ExitCode -eq 0) {
      $status = ConvertFrom-CliJson $result.Text
      if ($status) {
        $last = $status
        if ($status.role -eq 'editor' -and $status.lifecycle -eq 'map' -and $status.ready -eq $true -and $status.edit_mode -eq $true) {
          return $status
        }
      }
    }
    Start-Sleep -Seconds 2
  }
  if ($last) {
    throw "编辑器没到 editor/map/ready（role=$($last.role) lifecycle=$($last.lifecycle) ready=$($last.ready) state=$($last.editor_state)）"
  }
  throw '编辑器 MCP 一直没起来'
}

function Wait-ForStatus {
  param([string]$Port, [scriptblock]$Predicate, [int]$TimeoutSeconds, [string]$What)
  $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
  while ((Get-Date) -lt $deadline) {
    $result = Invoke-EditorCli @('--timeout', '10', '--editor-instance', $Port, 'status', '--json')
    if ($result.ExitCode -eq 0) {
      $status = ConvertFrom-CliJson $result.Text
      if ($status -and (& $Predicate $status)) { return $status }
    }
    Start-Sleep -Milliseconds 500
  }
  throw "等待超时：$What"
}

if (-not (Test-Path -LiteralPath $CliPath)) { throw "找不到 editor-cli：$CliPath" }
if (-not (Test-Path -LiteralPath $probePath)) { throw "找不到 probe.lua：$probePath" }

Write-Host "[WF-PROBE] start map=$Map"

$startedHere = $false
$port = $null
$instance = Find-Instance -MapRef $Map
if ($instance) {
  $port = "$($instance.http_port)"
  Write-Host "[WF-PROBE] reuse existing instance pid=$($instance.pid) http_port=$port"
} else {
  $start = Invoke-EditorCli @('start', '--map', $Map, '--wait-ready', '--wait-timeout', "$ReadyTimeoutSeconds", '--timeout', '60', '--json')
  Write-Host $start.Text
  if ($start.ExitCode -ne 0) { throw "start 失败（$($start.ExitCode)）：$($start.Text)" }
  $startedHere = $true
  $startInfo = ConvertFrom-CliJson $start.Text
  if ($startInfo -and $startInfo.http_port) {
    $port = "$($startInfo.http_port)"
  } else {
    $instance = Find-Instance -MapRef $Map
    if (-not $instance) { throw "启动后在实例列表里找不到 map=$Map" }
    $port = "$($instance.http_port)"
  }
}

$playStarted = $false
$status = $null
try {
  $status = Wait-ForEditorReady -Port $port -TimeoutSeconds $ReadyTimeoutSeconds
  if ($status.editor_mode -ne 'se') { throw "目标编辑器不是 SE（editor_mode=$($status.editor_mode)）" }
  if ($status.map_id -and $status.map_id -ne $Map -and $status.map_name -ne $Map) {
    throw "实例上打开的是另一张图（$($status.map_name) / $($status.map_id)）"
  }
  Write-Host "[WF-PROBE] editor map=$($status.map_name) http_port=$port mode=$($status.editor_mode) log=$($status.log_file)"

  $play = $null
  for ($attempt = 1; $attempt -le 6; $attempt++) {
    $play = Invoke-EditorCli @('--timeout', '30', '--editor-instance', $port, 'play', 'start', '--wait-ready', '--wait-timeout', "$ReadyTimeoutSeconds", '--json')
    if ($play.ExitCode -eq 0) { break }
    if ($play.Text -notmatch 'method not found: run_playtest' -or $attempt -eq 6) { break }
    Write-Host "[WF-PROBE] play start 撞上未就绪（-32601），第 $attempt 次重试"
    Start-Sleep -Seconds 5
  }
  Write-Host $play.Text
  if ($play.ExitCode -ne 0) { throw "play start 失败（$($play.ExitCode)）：$($play.Text)" }
  $playStarted = $true

  $live = Wait-ForStatus -Port $port -TimeoutSeconds $ReadyTimeoutSeconds -What 'in_game_runtime=true' -Predicate {
    param($s)
    $s.in_game_runtime -eq $true -and $s.editor_state -eq 'playing'
  }
  $session = $live.play_session
  $logPath = $live.log_file
  if (-not $logPath) { $logPath = $status.log_file }
  Write-Host "[WF-PROBE] play session=$session log=$logPath"

  $exec = Invoke-EditorCli @('--timeout', '30', '--editor-instance', $port, 'exec', '--platform', 'server', '--file', $probePath, '--json')
  Write-Host $exec.Text
  if ($exec.ExitCode -ne 0) { throw "exec 提交失败（$($exec.ExitCode)）：$($exec.Text)" }

  Start-Sleep -Seconds $LogWaitSeconds
  $grep = Invoke-EditorCli @('log', 'grep', '\[WF-PROBE\]', '--log-path', "$logPath", '--play-session', "$session", '--max-matches', '200', '--json')
  Write-Host '--- [WF-PROBE] log grep ---'
  Write-Host $grep.Text

  if ($grep.Text -notmatch 'END se-sandbox-probe') {
    Write-Host '--- [WF-PROBE] END missing; server log tail ---'
    $tail = Invoke-EditorCli @('log', 'tail', '--lines', '40', '--platform', 'server', '--log-path', "$logPath", '--json')
    Write-Host $tail.Text
  }
} finally {
  if ($playStarted) {
    $stopPlay = Invoke-EditorCli @('--timeout', '30', '--editor-instance', $port, 'play', 'stop', '--json')
    Write-Host $stopPlay.Text
    try {
      Wait-ForStatus -Port $port -TimeoutSeconds 60 -What '编辑器回到 idle' -Predicate {
        param($s)
        $s.edit_mode -eq $true -and $s.in_game_runtime -eq $false -and $s.editor_state -eq 'idle'
      } | Out-Null
    } catch {
      Write-Host "[WF-PROBE] warn $($_.Exception.Message)"
    }
  }
  if ($startedHere -and $port) {
    Write-Host "[WF-PROBE] stopping the editor instance this run started (http_port=$port)"
    Invoke-EditorCli @('stop', "$port") | Out-Null
  }
}
