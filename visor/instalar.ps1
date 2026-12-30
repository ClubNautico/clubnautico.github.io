# Instala o actualiza el visor en Videos\visor. No toca los videos de Videos\Natacion.
$ErrorActionPreference = 'Stop'
$videos = [Environment]::GetFolderPath('MyVideos')
if (-not $videos) { throw 'No encuentro la carpeta Videos de este usuario.' }
$destino = Join-Path $videos 'visor'
New-Item -ItemType Directory -Force -Path $destino, (Join-Path $videos 'Natacion') | Out-Null
if ((Resolve-Path -LiteralPath $PSScriptRoot).Path -ne (Resolve-Path -LiteralPath $destino).Path) {
    Get-ChildItem -LiteralPath $PSScriptRoot | Copy-Item -Destination $destino -Recurse -Force
}
Get-ChildItem -LiteralPath $destino -Recurse -File | Unblock-File
foreach ($f in 'Importar.bat', 'importar.ps1', 'index.html', 'GUIA.html') {
    if (-not (Test-Path -LiteralPath (Join-Path $destino $f))) { throw "Falta $f en el paquete. Extrae el zip completo y repite." }
}
Write-Host "Instalado en $destino" -ForegroundColor Green
try {
    $a = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Importar GoPro.lnk'))
    $a.TargetPath = Join-Path $destino 'Importar.bat'
    $a.WorkingDirectory = $destino
    $a.Save()
    Write-Host 'Acceso directo en el escritorio: Importar GoPro' -ForegroundColor Green
} catch { Write-Host "No pude crear el acceso directo. Abre $destino\Importar.bat directamente." -ForegroundColor Yellow }
