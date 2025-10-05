param(
  [int]$DurationSeconds = 90,
  [string]$OutFile = ".\node_stats.csv"
)

if (Test-Path $OutFile) { Remove-Item $OutFile -ErrorAction SilentlyContinue }
"timestamp,pid,cpu_seconds,workingSetKB,privateKB" | Out-File -Encoding ASCII $OutFile

$end = (Get-Date).AddSeconds($DurationSeconds)

while ((Get-Date) -lt $end) {
  $ts = (Get-Date).ToString("o")
  $nodes = Get-Process -Name node -ErrorAction SilentlyContinue
  if ($nodes) {
    foreach ($p in $nodes) {
      $line = "{0},{1},{2},{3},{4}" -f $ts, $p.Id, [math]::Round($p.CPU,2), [math]::Round($p.WorkingSet64/1024,2), [math]::Round($p.PrivateMemorySize64/1024,2)
      $line | Out-File -Append -Encoding ASCII $OutFile
    }
  } else {
    "$ts,,-,-,-" | Out-File -Append -Encoding ASCII $OutFile
  }
  Start-Sleep -Seconds 1
}

Write-Host "Muestreo guardado en $OutFile"
