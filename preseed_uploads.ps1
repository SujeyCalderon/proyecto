param(
  [int]$N = 200,
  [string]$FilePath = ".\testdata\1mb.bin",
  [string]$ServerUrl = "http://localhost:3000",
  [string]$OutCsv = ".\ids.csv",
  [int]$DelayMs = 100
)

if (!(Test-Path $FilePath)) { Write-Error "File not found: $FilePath"; exit 1 }
if (Test-Path $OutCsv) { Remove-Item $OutCsv }

for ($i=1; $i -le $N; $i++) {
  Write-Host "[$i/$N] Uploading..."
  try {
    # usamos curl.exe (el binario real) para enviar multipart/form-data
    $fileParam = "file=@" + (Resolve-Path $FilePath)
    $url = "$ServerUrl/files/upload"
    $resp = & curl.exe -s -F $fileParam $url
    # curl.exe devuelve texto JSON en stdout; lo parseamos
    try {
      $obj = $resp | ConvertFrom-Json
      if ($obj.id) {
        $obj.id | Out-File -Append -Encoding ASCII $OutCsv
        Write-Host " -> id: $($obj.id)"
      } else {
        Write-Warning "No id in response: $resp"
      }
    } catch {
      Write-Warning "Error parsing JSON response: $resp"
    }
  } catch {
    Write-Warning "Error uploading: $_"
  }
  Start-Sleep -Milliseconds $DelayMs
}
Write-Host "Done. ids written to $OutCsv"
