@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0importar.ps1"
echo.
echo Fin. Pulsa una tecla para cerrar esta ventana.
pause >nul
