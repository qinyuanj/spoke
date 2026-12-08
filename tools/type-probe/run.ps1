$ErrorActionPreference = "Stop"

$probeDir = $PSScriptRoot
$repoRoot = (Resolve-Path (Join-Path $probeDir "..\..")).Path
$config = Join-Path $probeDir ".emmyrc.json"
$negative = Join-Path $probeDir "negative.lua"

$baseIgnore = ".agents/**,.git/**,.toolcache/**,assets/**,docs/**,learning-records/**,lessons/**,reference/**,tests/**,tmp/**,tools/se-*/**"

Write-Host "[type-probe] Checking positive.lua (expect 0 warnings/errors)..."
emmylua_check -c $config -i "$baseIgnore,tools/type-probe/negative.lua" --warnings-as-errors $repoRoot
if ($LASTEXITCODE -ne 0) {
  throw "positive.lua failed emmylua_check"
}

Write-Host "[type-probe] Checking negative.lua expected diagnostics..."
$jsonPath = Join-Path ([System.IO.Path]::GetTempPath()) ("spoke-type-probe-" + [guid]::NewGuid().ToString("N") + ".json")
try {
  emmylua_check -c $config -i "$baseIgnore,tools/type-probe/positive.lua" -f json --output $jsonPath $repoRoot | Out-Null
  $report = Get-Content $jsonPath -Raw | ConvertFrom-Json
  $actual = @{}
  foreach ($entry in $report) {
    if ($entry.file -notlike "*tools/type-probe/negative.lua") {
      continue
    }
    foreach ($diag in $entry.diagnostics) {
      $line = [int]$diag.range.start.line + 1
      if (-not $actual.ContainsKey($line)) {
        $actual[$line] = @()
      }
      $actual[$line] += $diag.code
    }
  }

  $lines = Get-Content $negative
  $expectedCount = 0
  $failures = @()
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $lineNo = $i + 1
    if ($lines[$i] -match "--\s*EXPECT:\s*([a-z-]+)") {
      $expectedCode = $Matches[1]
      $expectedCount++
      if (-not $actual.ContainsKey($lineNo) -or ($actual[$lineNo] -notcontains $expectedCode)) {
        $got = if ($actual.ContainsKey($lineNo)) { $actual[$lineNo] -join ", " } else { "<none>" }
        $failures += "line ${lineNo}: expected [$expectedCode], got [$got]"
      }
    }
  }

  if ($failures.Count -gt 0) {
    $failures | ForEach-Object { Write-Error $_ }
    exit 1
  }
  Write-Host "[type-probe] PASS: positive.lua clean, negative.lua matched all $expectedCount expected diagnostics."
} finally {
  if (Test-Path $jsonPath) {
    Remove-Item $jsonPath -Force
  }
}
