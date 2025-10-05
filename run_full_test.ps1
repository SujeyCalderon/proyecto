<#
run_full_test.ps1
Ejecutar prueba de carga + muestreo y generar resumen.
Guarda este archivo en la carpeta donde están sample_node_stats.ps1 y preseed_uploads.ps1
#>

param(
    [ValidateSet("single","cluster")]
    [string]$Mode = "single",

    [int]$NumUploads = 50,
    [int]$DelayMs = 100,
    [int]$DurationStats = 90,

    [string]$ServerUrl = "http://localhost:3000",
    [string]$FilePath = ".\testdata\1mb.bin"
)

# ---------------------------
# Preparación de carpetas
# ---------------------------
$now = Get-Date -Format "yyyyMMdd_HHmmss"
$baseFolder = Join-Path -Path (Get-Location) -ChildPath ("performance_reports\$Mode" + "_" + $now)
if (-not (Test-Path $baseFolder)) { New-Item -ItemType Directory -Path $baseFolder -Force | Out-Null }

$uploadCsv   = Join-Path $baseFolder "results_ids.csv"
$nodeCsv     = Join-Path $baseFolder "node_stats.csv"
$summaryCsv  = Join-Path $baseFolder "summary_metrics.csv"
$uploadsLog  = Join-Path $baseFolder "uploads_detailed.csv"

# Inicializar archivos
"Index,Id,Success,DurationMs" | Out-File -Encoding ASCII $uploadsLog
"timestamp,pid,cpu_seconds,workingSetKB,privateKB" | Out-File -Encoding ASCII $nodeCsv
"Metric,Value" | Out-File -Encoding ASCII $summaryCsv

Write-Host "[INFO] Report folder: $baseFolder`n"

# ---------------------------
# Validaciones
# ---------------------------
if (-not (Test-Path $FilePath)) {
    Write-Error "File not found: $FilePath"
    exit 1
}

# Confirmar que sample_node_stats.ps1 existe
$sampleScript = ".\sample_node_stats.ps1"
if (-not (Test-Path $sampleScript)) {
    Write-Error "No se encuentra sample_node_stats.ps1 en el directorio actual."
    exit 1
}

# ---------------------------
# 1) Iniciar muestreo de Node.js (en proceso separado)
# ---------------------------
Write-Host "[INFO] Iniciando muestreo de Node.js por $DurationStats segundos..."
# Construimos el argumento con comillas seguras
$arg = "-NoProfile -ExecutionPolicy Bypass -File `"$sampleScript`" -DurationSeconds $DurationStats -OutFile `"$nodeCsv`""
$statsProc = Start-Process -FilePath powershell -ArgumentList $arg -WindowStyle Hidden -PassThru

Start-Sleep -Seconds 2   # breve espera para que el muestreo arranque

# ---------------------------
# 2) Ejecutar uploads midiendo tiempo por request (secuencial)
# ---------------------------
Write-Host "[INFO] Ejecutando $NumUploads uploads a $ServerUrl ..."
$uploadResults = @()
for ($i = 1; $i -le $NumUploads; $i++) {
    $start = Get-Date
    try {
        $fileParam = "file=@" + (Resolve-Path $FilePath)
        $url = "$ServerUrl/files/upload"

        # Ejecutar curl.exe (binario) para multipart/form-data
        $resp = & curl.exe -s -F $fileParam $url

        $end = Get-Date
        $duration = ($end - $start).TotalMilliseconds

        # Intentar parsear JSON
        $id = ""
        $success = $false
        try {
            $obj = $resp | ConvertFrom-Json -ErrorAction Stop
            if ($obj.id) { $id = $obj.id; $success = $true }
        } catch {
            # no JSON o error en respuesta
            $id = ""
            $success = $false
        }

        # Guardar línea en CSVs
        if ($success) { $id | Out-File -Append -Encoding ASCII $uploadCsv }
        $line = "{0},{1},{2},{3}" -f $i,($id),$success,([math]::Round($duration,2))
        $line | Out-File -Append -Encoding ASCII $uploadsLog

        Write-Host ("[{0}/{1}] Success={2} Id={3} Time={4}ms" -f $i,$NumUploads,$success,$id,[math]::Round($duration,2))
    } catch {
        $end = Get-Date
        $duration = ($end - $start).TotalMilliseconds
        $line = "{0},,False,{1}" -f $i,([math]::Round($duration,2))
        $line | Out-File -Append -Encoding ASCII $uploadsLog
        Write-Warning ("[{0}/{1}] ERROR durante upload: {2}" -f $i,$NumUploads,$_ )
    }

    Start-Sleep -Milliseconds $DelayMs
}

# ---------------------------
# 3) Esperar a que termine el muestreo (por si quedó corriendo)
# ---------------------------
try {
    if ($statsProc -and ($statsProc.HasExited -eq $false)) {
        Write-Host "[INFO] Esperando a que termine el proceso de muestreo (PID $($statsProc.Id))..."
        Wait-Process -Id $statsProc.Id -ErrorAction SilentlyContinue
    }
} catch {
    Write-Warning "[WARN] Error esperando al proceso de muestreo: $_"
}

# ---------------------------
# 4) Procesar resultados y generar resumen
# ---------------------------
Write-Host "[INFO] Procesando resultados..."

# Uploads: leer uploads_detailed.csv
$uploads = Import-Csv -Path $uploadsLog -Header Index,Id,Success,DurationMs | Where-Object { $_.Index -ne "Index" }

$total = $uploads.Count
$successCount = ($uploads | Where-Object { $_.Success -eq "True" -or $_.Success -eq "true" }).Count
$failCount = $total - $successCount
$avgDuration = 0
if ($total -gt 0) {
    $avgDuration = [math]::Round(($uploads | Measure-Object DurationMs -Average).Average,2)
}

# Throughput estimado: usamos duración real del muestreo si existe, si no sumamos tiempos
$nodeLines = (Get-Content $nodeCsv | Where-Object { $_ -ne "" }).Count
if ($nodeLines -gt 0) {
    # asumimos 1 muestra por segundo
    $durationSeconds = $nodeLines
} else {
    # fallback: aproximamos por suma de durations / 1000
    $durationSeconds = [math]::Round(($uploads | Measure-Object DurationMs -Sum).Sum / 1000,2)
    if ($durationSeconds -eq 0) { $durationSeconds = 1 }
}
$throughput = [math]::Round(($successCount / $durationSeconds), 2)

# Node stats: importar y calcular promedios (si hay datos)
$avgCpu = 0; $avgWorkingSet = 0; $avgPrivate = 0
if (Test-Path $nodeCsv) {
    try {
        $nodeData = Import-Csv $nodeCsv
        if ($nodeData.Count -gt 0) {
            # Convertir campos a número si vienen como string
            $nodeData | ForEach-Object {
                $_.cpu_seconds = [double]$_.cpu_seconds
                $_.workingSetKB = [double]$_.workingSetKB
                $_.privateKB = [double]$_.privateKB
            }
            $avgCpu = [math]::Round(($nodeData | Measure-Object cpu_seconds -Average).Average, 2)
            $avgWorkingSet = [math]::Round(($nodeData | Measure-Object workingSetKB -Average).Average, 2)
            $avgPrivate = [math]::Round(($nodeData | Measure-Object privateKB -Average).Average, 2)
        }
    } catch {
        Write-Warning "[WARN] No se pudieron procesar node_stats.csv: $_"
    }
}

# Guardar resumen
$summary = @(
    "Metric,Value",
    "Mode,$Mode",
    "Timestamp,$now",
    "NumRequestedUploads,$NumUploads",
    "TotalAttempts,$total",
    "SuccessfulUploads,$successCount",
    "FailedUploads,$failCount",
    "AvgUploadTimeMs,$avgDuration",
    "ThroughputUploadsPerSec,$throughput",
    "AvgNodeCpuSeconds,$avgCpu",
    "AvgNodeWorkingSetKB,$avgWorkingSet",
    "AvgNodePrivateKB,$avgPrivate"
)
$summary | Out-File -Encoding ASCII $summaryCsv

Write-Host "`n[RESULT] Resumen generado en: $summaryCsv"
Write-Host "[RESULT] Uploads detailed: $uploadsLog"
Write-Host "[RESULT] Node stats: $nodeCsv"
Write-Host "[DONE] Carpeta de reporte: $baseFolder"

# Abrir carpeta de resultados
Start-Process -FilePath $baseFolder
