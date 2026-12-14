$ErrorActionPreference = 'Stop'
$folder = $PSScriptRoot
$source = Join-Path $folder 'MarantzRemote.ps1'
$output = Join-Path $folder 'MarantzRemote.exe'
$helper = Join-Path $folder 'MarantzRemoteHotKeys.cs'
$icon = Join-Path $folder 'MarantzRemote.ico'

if (-not (Test-Path -LiteralPath $source)) { throw "Fichier introuvable : $source" }
if (-not (Test-Path -LiteralPath $helper)) { throw "Fichier introuvable : $helper" }
if (-not (Test-Path -LiteralPath $icon)) { throw "Fichier introuvable : $icon" }

# Validate the application script before downloading or running the compiler.
$tokens = $null
$parseErrors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count -gt 0) {
    $parseErrors | ForEach-Object { Write-Host $_.Message -ForegroundColor Red }
    throw 'Le script MarantzRemote.ps1 contient des erreurs de syntaxe.'
}

Write-Host 'Préparation de la compilation de Marantz Remote...' -ForegroundColor Cyan
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$availableModule = Get-Module -ListAvailable -Name ps2exe | Sort-Object Version -Descending | Select-Object -First 1
if (-not $availableModule -or $availableModule.Version -lt [version]'1.0.18') {
    Write-Host 'Installation / mise a jour de PS2EXE pour votre compte Windows...' -ForegroundColor Yellow
    Write-Host 'PowerShell peut demander de confirmer la provenance PowerShell Gallery.' -ForegroundColor Gray
    Install-Module -Name ps2exe -MinimumVersion 1.0.18 -Scope CurrentUser -Force -AllowClobber
}

Import-Module ps2exe -MinimumVersion 1.0.18 -Force
$embeddedFiles = @{ '.\MarantzRemoteHotKeys.cs' = $helper; '.\MarantzRemote.ico' = $icon }

Write-Host 'Compilation de MarantzRemote.exe...' -ForegroundColor Cyan
Invoke-PS2EXE -inputFile $source -outputFile $output -STA -noConsole -DPIAware -supportOS `
    -iconFile $icon -title 'Marantz Remote' -description 'Télécommande réseau locale pour amplificateurs AV compatibles' `
    -product 'Marantz Remote' -company 'Marantz Remote contributors' -version '1.0.0.0' `
    -embedFiles $embeddedFiles

if (-not (Test-Path -LiteralPath $output)) { throw 'La compilation n''a pas généré MarantzRemote.exe.' }
Write-Host ''
Write-Host 'Compilation terminée !' -ForegroundColor Green
Write-Host "EXE : $output" -ForegroundColor Green
Write-Host "Vous pouvez maintenant lancer MarantzRemote.exe. Le code auxiliaire et l'icône sont intégrés et extraits automatiquement au démarrage." -ForegroundColor Gray
