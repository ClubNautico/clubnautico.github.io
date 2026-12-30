# Pruebas de importar.ps1 sin camaras reales. Ejecutar: .\importar.pruebas.ps1
. (Join-Path (Split-Path -Parent $PSScriptRoot) 'importar.ps1')

function Afirmar([bool]$cond, [string]$nombre) {
    if (-not $cond) { throw "FALLA: $nombre" }
    Write-Host "OK  $nombre"
}

function Item($nombre, [bool]$carpeta, $hijos, [long]$tam, [string]$cont, $fecha) {
    $o = [pscustomobject]@{ Name = $nombre; IsFolder = $carpeta; IsFileSystem = $false; Size = $tam; ModifyDate = $fecha; Contenido = $cont; Hijos = @($hijos) }
    $o | Add-Member -MemberType ScriptMethod -Name Items -Value { return ,$this.Hijos }
    $o | Add-Member -MemberType ScriptProperty -Name GetFolder -Value { return $this }
    $o | Add-Member -MemberType ScriptMethod -Name ExtendedProperty -Value { param($p) return $null }
    return $o
}

# Shell falso: NameSpace(17) da los dispositivos; NameSpace(carpeta) da un destino con CopyHere.
# CopyHere crea el archivo con OTRO nombre (como MTP) y puede fallar una vez si esta en Fallar.
function Nuevo-Shell($dispositivos) {
    $sh = [pscustomobject]@{ Dispositivos = @($dispositivos); Fallar = @{} }
    $sh | Add-Member -MemberType ScriptMethod -Name NameSpace -Value {
        param($x)
        $o = [pscustomobject]@{ Dir = $x; Fallar = $this.Fallar; Hijos = $this.Dispositivos }
        $o | Add-Member -MemberType ScriptMethod -Name Items -Value { return ,$this.Hijos }
        $o | Add-Member -MemberType ScriptMethod -Name CopyHere -Value {
            param($it, $flags)
            if ($this.Fallar.ContainsKey($it.Name)) { $this.Fallar.Remove($it.Name); throw 'fallo simulado de MTP' }
            [IO.File]::WriteAllText((Join-Path $this.Dir ($it.Name + '.MP4')), $it.Contenido)
        }
        return $o
    }
    return $sh
}

Afirmar ((Get-Rol 'HERO8 Black') -eq 'fuera') 'HERO8 es fuera'
Afirmar ((Get-Rol 'HERO10 Black') -eq 'dentro') 'HERO10 es dentro'
Afirmar ($null -eq (Get-Rol 'GoPro')) 'sin modelo no hay rol'
Afirmar ((Get-Parte 'GH020123') -eq 2) 'parte 02 se detecta, sin extension'
Afirmar ((Get-Parte 'GX010045.MP4') -eq 1) 'HEVC GX parte 01'
Afirmar ((Es-Video 'GH010123' 500) -eq $false) 'sin extension y pequeno no es video (THM)'
Afirmar ((Es-Video 'GH010123' 2000000) -eq $true) 'sin extension y grande si es video'
Afirmar ((Es-Video 'GH010123.THM' 2000000) -eq $false) 'THM con extension no es video'
Afirmar ((Get-Clave ([pscustomobject]@{ Rol = 'fuera'; Nombre = 'GH010123'; Tamano = 9 })) -eq (Get-Clave ([pscustomobject]@{ Rol = 'fuera'; Nombre = 'gh010123.MP4'; Tamano = 9 }))) 'misma clave con o sin extension'
Afirmar ((Limpiar-Nombre 'Ana/Luis') -eq 'Ana_Luis') 'limpia barras'
Afirmar ((Limpiar-Nombre 'CON') -eq '_CON') 'nombre reservado de Windows'
Afirmar ((Limpiar-Nombre ' Juan. ') -eq 'Juan') 'quita punto y espacios finales'
Afirmar ((Limpiar-Nombre '..') -eq '_') 'no acepta ..'
Afirmar (@(Get-Parejas @(1, 2) @(1, 2, 3)).Count -eq 3) 'parejas con sobrantes'
Afirmar ((Fecha-Buena ([datetime]'2000-01-01')).Year -ge 2015) 'fecha antigua se cambia por la actual'

$base = Join-Path ([IO.Path]::GetTempPath()) ('importar-prueba-' + [guid]::NewGuid().ToString('N'))
try {
    $dir = Join-Path $base 'Ana'
    New-Item -ItemType Directory -Path (Join-Path $dir '2026-12-30') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $dir '2026-12-30\120000_fuera.mp4'), 'x')
    $d = Get-Destino $dir ([datetime]'2026-12-30 12:00:00') @('fuera', 'dentro')
    Afirmar ($d[1] -eq '120001') 'si el nombre existe, suma un segundo'

    # Camara USB falsa: nombres sin extension, THM pequeno, parte 02, fecha vacia.
    $grande = 'x' * 1100000
    $gopro = Item '100GOPRO' $true @(
        (Item 'GH010123' $false $null 1100000 $grande $null),
        (Item 'GH010124' $false $null 1000 'thm' $null),
        (Item 'GH020123' $false $null 1100000 $grande $null),
        (Item 'GX010125.MP4' $false $null 3 'abc' ([datetime]'2026-12-30 11:00:00'))
    ) 0 $null $null
    $dcim = Item 'DCIM' $true @($gopro) 0 $null $null
    $dev = Item 'HERO8 Black' $true @((Item 'Interna' $true @($dcim) 0 $null $null)) 0 $null $null
    $dev.IsFileSystem = $false
    $script:Shell = Nuevo-Shell @($dev)
    $script:Cont = @()
    $usb = @(Get-TomasUsb)
    Afirmar ($usb.Count -eq 2) 'USB: solo GH010123 y GX010125 (THM y parte 02 fuera)'
    Afirmar (($usb | Where-Object { $_.Nombre -eq 'GH010123' }).Rol -eq 'fuera') 'USB: rol por nombre del dispositivo'
    Afirmar ($script:Cont -contains 'GH020123') 'USB: parte 02 queda como aviso'
    Afirmar (((Get-Date) - ($usb | Where-Object { $_.Nombre -eq 'GH010123' }).Fecha).TotalDays -lt 1) 'USB: fecha vacia usa la hora actual'

    # Copia USB: el archivo aparece con otro nombre; se espera al unico archivo de la carpeta temporal.
    $temp = Join-Path $base 'temp'
    New-Item -ItemType Directory -Path $temp | Out-Null
    $gx = $usb | Where-Object { $_.Nombre -eq 'GX010125.MP4' }
    $script:Shell.Fallar['GX010125.MP4'] = 1
    Afirmar ($null -eq (Copiar $gx $temp)) 'copia fallida no devuelve archivo'
    $ok = Copiar $gx $temp
    Afirmar ($ok -and (Get-Content -LiteralPath $ok -Raw) -eq 'abc') 'reintento: copia correcta tras fallo'
    $ok2 = Copiar ($usb | Where-Object { $_.Nombre -eq 'GH010123' }) $temp
    Afirmar ($ok2 -and (Get-Item -LiteralPath $ok2).Length -eq 1100000) 'copia USB con tamano verificado'

    # Tarjeta SD falsa.
    $card = Join-Path $base 'tarjeta'
    New-Item -ItemType Directory -Path (Join-Path $card 'DCIM\100GOPRO'), (Join-Path $card 'MISC') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $card 'MISC\version.txt'), 'Camera type: HERO10 Black')
    [IO.File]::WriteAllText((Join-Path $card 'DCIM\100GOPRO\GX010001.MP4'), 'abcdef')
    [IO.File]::WriteAllText((Join-Path $card 'DCIM\100GOPRO\GH020001.MP4'), 'zz')
    $t = @(Get-TomasTarjeta $card)
    Afirmar ($t.Count -eq 1 -and $t[0].Rol -eq 'dentro') 'tarjeta: solo parte 01 y rol por version.txt'
    $c = Copiar $t[0] $temp
    Afirmar ($c -and (Get-Content -LiteralPath $c -Raw) -eq 'abcdef') 'copia SD con tamano verificado'
    Afirmar ((Get-Content -LiteralPath (Join-Path $card 'DCIM\100GOPRO\GX010001.MP4') -Raw) -eq 'abcdef') 'la tarjeta original no cambia'
} finally {
    Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host 'Todas las pruebas pasaron.'
