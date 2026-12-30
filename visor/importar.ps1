# importar.ps1: copia los videos nuevos de las GoPro al portatil y los empareja por toma.
# Solo LEE las camaras y tarjetas. Compatible con Windows PowerShell 5.1.

$Raiz = Join-Path ([Environment]::GetFolderPath('MyVideos')) 'Natacion'
$ModeloFuera = 'HERO8'
$ModeloDentro = 'HERO10'
$script:Shell = $null      # Shell.Application para las camaras USB (lo crea Principal)
$script:Unidades = $null   # carpetas de tarjetas a leer en vez de las unidades reales (pruebas)
$script:Cont = @()

function Get-Rol([string]$texto) {
    if ($texto -match $ModeloDentro) { return 'dentro' }
    if ($texto -match $ModeloFuera) { return 'fuera' }
    return $null
}

# GH020123 es la parte 02; sin extension tambien vale.
function Get-Parte([string]$nombre) {
    if ($nombre -match '^G[HX](\d{2})\d{4}') { return [int]$matches[1] }
    return 1
}

# Windows oculta la extension: sin .MP4 solo vale si pesa mas de 1 MB (asi se descarta GH010123.THM).
function Es-Video([string]$nombre, [long]$tam) {
    if ($nombre -notmatch '^G[HX]\d{6}(\.MP4)?$') { return $false }
    return ($nombre -match '\.MP4$' -or $tam -gt 1MB)
}

function Limpiar-Nombre([string]$texto) {
    $n = [regex]::Replace($texto.Trim(), '[\\/:*?"<>|\x00-\x1F]', '_').Replace('..', '_').TrimEnd('. ').Trim()
    if ($n -eq '') { return 'Sin nombre' }
    if ($n -match '^(CON|PRN|AUX|NUL|COM[0-9]|LPT[0-9])(\..*)?$') { $n = '_' + $n }
    return $n
}

function Tam([long]$b) {
    if ($b -ge 1GB) { return ('{0:N1} GB' -f ($b / 1GB)) }
    return ('{0:N0} MB' -f ($b / 1MB))
}

# Clave sin fecha (las fechas de MTP pueden venir vacias o mal): misma clave para USB y tarjeta.
function Get-Clave($t) {
    return ('{0}|{1}|{2}' -f $t.Rol, [IO.Path]::GetFileNameWithoutExtension($t.Nombre).ToUpper(), $t.Tamano)
}

function Fecha-Buena($f) {
    if ($f -and $f.Year -ge 2015) { return $f }
    return (Get-Date)
}

# Toma k de fuera con toma k de dentro; si una falta, queda sin pareja.
function Get-Parejas($f, $d) {
    for ($k = 0; $k -lt [Math]::Max($f.Count, $d.Count); $k++) {
        [pscustomobject]@{ Fuera = $(if ($k -lt $f.Count) { $f[$k] }); Dentro = $(if ($k -lt $d.Count) { $d[$k] }) }
    }
}

# Primera hora libre: si ya hay archivo con ese nombre, suma un segundo. Devuelve carpeta y prefijo HHmmss.
function Get-Destino([string]$carpeta, [datetime]$fecha, $roles) {
    $f = $fecha
    while ($true) {
        $dir = Join-Path $carpeta $f.ToString('yyyy-MM-dd')
        $pre = $f.ToString('HHmmss')
        $libre = $true
        foreach ($r in $roles) { if (Test-Path -LiteralPath (Join-Path $dir ('{0}_{1}.mp4' -f $pre, $r))) { $libre = $false } }
        if ($libre) { return @($dir, $pre) }
        $f = $f.AddSeconds(1)
    }
}

function Anotar([string]$ruta, [string]$linea) {
    [IO.File]::AppendAllText($ruta, $linea + "`r`n", (New-Object Text.UTF8Encoding $false))
}

function Toma($rol, $nombre, [long]$tam, $fecha, $origen, $ruta, $item) {
    [pscustomobject]@{ Rol = $rol; Nombre = $nombre; Tamano = $tam; Fecha = (Fecha-Buena $fecha); Origen = $origen; Ruta = $ruta; Item = $item }
}

function Preguntar-Rol([string]$etiqueta) {
    while ($true) {
        $r = Read-Host ("No se que camara es '{0}'. Escribe F si es la de FUERA o D si es la de DENTRO" -f $etiqueta)
        if ($r -match '^[fF]') { return 'fuera' }
        if ($r -match '^[dD]') { return 'dentro' }
    }
}

# Carpetas por nombre (DCIM, *GOPRO) hasta 'niv' niveles bajo 'c'.
function Buscar($c, [string]$patron, [int]$niv) {
    foreach ($it in @($c.Items())) {
        if ($it.IsFolder -and $it.Name -like $patron) { $it.GetFolder }
        elseif ($it.IsFolder -and $niv -gt 0) { Buscar $it.GetFolder $patron ($niv - 1) }
    }
}

# Camaras por USB (MTP), leidas con Shell.Application.
function Get-TomasUsb {
    foreach ($dev in @($script:Shell.NameSpace(17).Items())) {
        if ($dev.IsFileSystem -or $dev.Name -notmatch 'GoPro|HERO') { continue }
        $rol = Get-Rol $dev.Name
        if ($null -eq $rol) { $rol = Preguntar-Rol $dev.Name }
        foreach ($dcim in @(Buscar $dev.GetFolder 'DCIM' 1)) {
            foreach ($gp in @(Buscar $dcim '*GOPRO' 0)) {
                foreach ($it in @($gp.Items())) {
                    if ($it.IsFolder) { continue }
                    $tam = [long]$it.Size
                    try { $ext = $it.ExtendedProperty('System.Size'); if ($ext) { $tam = [long]$ext } } catch { }
                    if (-not (Es-Video $it.Name $tam)) { continue }
                    if ((Get-Parte $it.Name) -ne 1) { $script:Cont += $it.Name; continue }
                    Toma $rol $it.Name $tam $it.ModifyDate 'USB' $null $it
                }
            }
        }
    }
}

# Tarjeta SD: unidad con DCIM\*GOPRO. El modelo sale de MISC\version.txt.
function Get-TomasTarjeta([string]$raizU) {
    $dcim = Join-Path $raizU 'DCIM'
    if (-not (Test-Path -LiteralPath $dcim)) { return }
    $gps = @(Get-ChildItem -LiteralPath $dcim -Directory | Where-Object { $_.Name -like '*GOPRO' })
    if ($gps.Count -eq 0) { return }
    $ver = Join-Path (Join-Path $raizU 'MISC') 'version.txt'
    $linea = ''
    if (Test-Path -LiteralPath $ver) { $linea = [string](Get-Content -LiteralPath $ver | Where-Object { $_ -match 'camera type' } | Select-Object -First 1) }
    $rol = Get-Rol $linea
    if ($null -eq $rol) { $rol = Preguntar-Rol $raizU }
    foreach ($g in $gps) {
        foreach ($f in @(Get-ChildItem -LiteralPath $g.FullName -File)) {
            if (-not (Es-Video $f.Name $f.Length)) { continue }
            if ((Get-Parte $f.Name) -ne 1) { $script:Cont += $f.Name; continue }
            Toma $rol $f.Name $f.Length $f.LastWriteTime 'SD' $f.FullName $null
        }
    }
}

function Get-Tomas {
    if ($script:Unidades) { foreach ($r in $script:Unidades) { Get-TomasTarjeta $r }; return }
    if ($script:Shell) { try { Get-TomasUsb } catch { Write-Host 'Aviso: no pude leer las camaras por USB. Desconectalas, conectalas otra vez y pulsa Enter.' -ForegroundColor Yellow } }
    foreach ($d in [IO.DriveInfo]::GetDrives()) { if ($d.IsReady) { Get-TomasTarjeta $d.RootDirectory.FullName } }
}

function Abrible([string]$ruta) {
    try { ([IO.File]::Open($ruta, 'Open', 'Read', 'None')).Close(); return $true } catch { return $false }
}

# Espera al unico archivo que aparezca en 'dir' (el nombre puede cambiar al copiar por MTP).
# Con tamano conocido debe tener ese tamano; si no, 5 s sin cambios. Sin cambios 120 s = fallo.
function Esperar([string]$dir, [long]$tam) {
    $ult = -1; $est = 0; $cambio = Get-Date; $n = 0
    while (((Get-Date) - $cambio).TotalSeconds -le 120) {
        Start-Sleep -Milliseconds 1000
        $f = @(Get-ChildItem -LiteralPath $dir -File | Select-Object -First 1)
        if ($f.Count -eq 0) { continue }
        $s = $f[0].Length
        if ($s -eq $ult) { $est++ } else { $est = 0; $cambio = Get-Date; $ult = $s }
        if ((++$n) % 5 -eq 0) { Write-Host ('  ... {0} copiados' -f (Tam $s)) }
        if ($tam -gt 0) { $listo = ($s -eq $tam -and $est -ge 1) } else { $listo = ($est -ge 5) }
        if ($listo -and (Abrible $f[0].FullName)) { return $f[0].FullName }
    }
    return $null
}

function Copiar($t, [string]$temp) {
    $dir = Join-Path $temp ([guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir | Out-Null
    Write-Host ('Copiando {0} ({1})...' -f $t.Nombre, (Tam $t.Tamano))
    try {
        if ($t.Origen -eq 'SD') { Copy-Item -LiteralPath $t.Ruta -Destination $dir -ErrorAction Stop }
        else { $script:Shell.NameSpace($dir).CopyHere($t.Item, 20) }
        $ruta = Esperar $dir $t.Tamano
        if ($ruta) { return $ruta }
        Write-Host ('  La copia de {0} no termino o no tiene el tamano correcto.' -f $t.Nombre) -ForegroundColor Red
    } catch { Write-Host ('  No pude copiar {0}: {1}' -f $t.Nombre, $_.Exception.Message) -ForegroundColor Red }
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    return $null
}

function Mostrar-Lista([string]$titulo, $lista) {
    Write-Host ("Camara {0}:" -f $titulo) -ForegroundColor Cyan
    $i = 0
    foreach ($t in @($lista)) { $i++; Write-Host ("  {0}. {1}  {2}  {3}" -f $i, $t.Fecha.ToString('HH:mm:ss'), (Tam $t.Tamano), $t.Nombre) }
}

function Principal {
    if (-not $script:Shell -and -not $script:Unidades) { $script:Shell = New-Object -ComObject Shell.Application }
    New-Item -ItemType Directory -Force -Path $Raiz | Out-Null
    $reg = Join-Path $Raiz '.importados.txt'
    $temp = Join-Path $Raiz '.temp'
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force -Path $temp | Out-Null
    $ya = @{}
    if (Test-Path -LiteralPath $reg) { foreach ($l in [IO.File]::ReadAllLines($reg, [Text.Encoding]::UTF8)) { $ya[$l.Trim()] = 1 } }

    # Leer lo conectado y copiar lo nuevo al momento: asi un cambio de tarjeta no pierde nada.
    $pool = @{}; $saltar = @{}; $fallos = @{}; $vistos = @{}
    while ($true) {
        $tomas = @(Get-Tomas)
        foreach ($t in $tomas) { $vistos[$t.Rol] = 1 }
        $pend = @($tomas | Where-Object { $k = Get-Clave $_; -not ($ya.ContainsKey($k) -or $pool.ContainsKey($k) -or $saltar.ContainsKey($k)) })
        # Se pregunta antes de copiar: una tarjeta llena de videos viejos tardaria mucho.
        $viejas = @($pend | Where-Object { $_.Fecha.Date -ne (Get-Date).Date })
        if ($viejas.Count -gt 0) {
            if ($viejas.Count -eq $pend.Count) { Write-Host 'Ninguno de los videos nuevos es de hoy. Si los grabaste hoy, la camara tiene mal la fecha: escribe T.' -ForegroundColor Yellow }
            if ((Read-Host ('Hay {0} videos de otros dias. Enter = solo los de hoy, T = todos' -f $viejas.Count)) -notmatch '^[tT]') { foreach ($t in $viejas) { $saltar[(Get-Clave $t)] = 1 } }
        }
        foreach ($t in $pend) {
            $k = Get-Clave $t
            if ($saltar.ContainsKey($k)) { continue }
            $ruta = Copiar $t $temp
            if ($ruta) { $pool[$k] = [pscustomobject]@{ Rol = $t.Rol; Nombre = $t.Nombre; Tamano = $t.Tamano; Fecha = $t.Fecha; Ruta = $ruta }; $fallos.Remove($k) }
            else { $fallos[$k] = $t.Nombre }
        }
        if ($fallos.Count -gt 0) {
            Write-Host ('No se pudieron copiar: {0}' -f (($fallos.Values | Sort-Object) -join ', ')) -ForegroundColor Red
            if ((Read-Host 'Enter = intentar otra vez, S = seguir sin ellos') -match '^[sS]') { foreach ($k in @($fallos.Keys)) { $saltar[$k] = 1 }; $fallos.Clear() }
            continue
        }
        if ($vistos.Count -eq 0) {
            if ((Read-Host 'No encuentro ninguna GoPro. Conectalas o pon la tarjeta, pulsa Enter para buscar otra vez, o escribe S para salir') -match '^[sS]') { return }
            continue
        }
        $faltan = @(foreach ($r in 'fuera', 'dentro') { if (-not $vistos.ContainsKey($r)) { $r } })
        if ($faltan.Count -eq 0) { break }
        if ((Read-Host ('Falta la camara de {0}. Conectala o cambia la tarjeta, pulsa Enter; o escribe S para seguir solo con la que hay' -f $faltan[0].ToUpper())) -match '^[sS]') { break }
    }
    if ($script:Cont.Count -gt 0) {
        Write-Host ('Aviso: {0} videos son partes siguientes de otro video. No se importan; solo la parte 01.' -f @($script:Cont | Sort-Object -Unique).Count) -ForegroundColor Yellow
    }

    $nuevas = @($pool.Values | Sort-Object Fecha, Nombre)
    if ($nuevas.Count -eq 0) { Write-Host 'No hay videos nuevos para importar.' -ForegroundColor Green; return }

    $f = @($nuevas | Where-Object { $_.Rol -eq 'fuera' })
    $d = @($nuevas | Where-Object { $_.Rol -eq 'dentro' })
    Mostrar-Lista 'FUERA' $f
    Mostrar-Lista 'DENTRO' $d
    if ($f.Count -eq $d.Count) { $parejas = @(Get-Parejas $f $d) }
    else {
        Write-Host 'AVISO: las camaras tienen distinto numero de videos; puede faltar alguno. Compara las horas (pueden tener la hora distinta).' -ForegroundColor Yellow
        if ((Read-Host 'Escribe S para emparejarlos en orden de todos modos; cualquier otra tecla importa cada video sin pareja') -match '^[sS]') { $parejas = @(Get-Parejas $f $d) }
        else { $parejas = @($nuevas | ForEach-Object { if ($_.Rol -eq 'fuera') { [pscustomobject]@{ Fuera = $_; Dentro = $null } } else { [pscustomobject]@{ Fuera = $null; Dentro = $_ } } }) }
    }

    $trab = @()
    $ult = ''
    $n = 0
    foreach ($p in $parejas) {
        $n++
        $ref = $p.Fuera
        if ($null -eq $ref) { $ref = $p.Dentro }
        Write-Host ''
        Write-Host ('Toma {0}, hora {1}' -f $n, $ref.Fecha.ToString('HH:mm:ss')) -ForegroundColor Cyan
        Write-Host ('  Fuera:  ' + $(if ($p.Fuera) { $p.Fuera.Nombre + '  ' + (Tam $p.Fuera.Tamano) } else { '(falta)' }))
        Write-Host ('  Dentro: ' + $(if ($p.Dentro) { $p.Dentro.Nombre + '  ' + (Tam $p.Dentro.Tamano) } else { '(falta)' }))
        do {
            $pista = 'Nadador'
            if ($ult -ne '') { $pista += " (Enter = $ult)" }
            $in = (Read-Host $pista).Trim()
            if ($in -eq '') { $in = $ult }
        } while ($in -eq '')
        $ult = Limpiar-Nombre $in
        $trab += [pscustomobject]@{ P = $p; N = $ult }
    }

    $total = 0
    foreach ($j in $trab) {
        $lista = @(@($j.P.Fuera, $j.P.Dentro) | Where-Object { $_ })
        $dest = Get-Destino (Join-Path $Raiz $j.N) $lista[0].Fecha @($lista | ForEach-Object { $_.Rol })
        New-Item -ItemType Directory -Force -Path $dest[0] | Out-Null
        foreach ($t in $lista) {
            $fin = Join-Path $dest[0] ('{0}_{1}.mp4' -f $dest[1], $t.Rol)
            Move-Item -LiteralPath $t.Ruta -Destination $fin -ErrorAction Stop
            Anotar $reg (Get-Clave $t)
            $total++
            Write-Host ('  Guardado: {0}' -f $fin) -ForegroundColor Green
        }
    }
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host ''
    Write-Host ('Listo. Videos importados: {0}. Estan en {1}' -f $total, $Raiz) -ForegroundColor Green
}

# Solo se ejecuta al abrir el archivo; con un punto (dot-source) se carga sin correr, para probarlo.
if ($MyInvocation.InvocationName -ne '.') {
    try { Principal } catch { Write-Host ('Ha ocurrido un error: {0}. Revisa que la camara este encendida y conectada, y vuelve a intentarlo.' -f $_.Exception.Message) -ForegroundColor Red }
    $visor = Join-Path $PSScriptRoot 'index.html'
    if (Test-Path -LiteralPath $visor) { Start-Process -FilePath $visor }
}
