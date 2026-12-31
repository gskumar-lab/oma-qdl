param(
    [string]$Version = "1.5.3",
    [string]$QtDir = "",
    [switch]$SkipBuild
)

$ErrorActionPreference = "Stop"
$Root = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$BuildDir = Join-Path $Root "build\win-release"
$StageDir = Join-Path $Root "build\win-stage\simple-download-manager"

if ($QtDir -and (Test-Path (Join-Path $QtDir "bin"))) {
    $env:PATH = (Join-Path $QtDir "bin") + ";" + $env:PATH
}

if (-not $SkipBuild) {
    New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
    Push-Location $BuildDir
    try {
        & qmake (Join-Path $Root "simple-download-manager.pro") CONFIG+=release
        if (Get-Command jom -ErrorAction SilentlyContinue) {
            & jom
        } elseif (Get-Command nmake -ErrorAction SilentlyContinue) {
            & nmake
        } else {
            & mingw32-make -j4
        }
        if ($LASTEXITCODE -ne 0) { throw "Build failed" }
    } finally {
        Pop-Location
    }
}

$ExePath = @(
    (Join-Path $BuildDir "release\simple-download-manager.exe"),
    (Join-Path $BuildDir "simple-download-manager.exe")
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $ExePath) { throw "Built executable not found in $BuildDir" }

if (Test-Path $StageDir) { Remove-Item -Recurse -Force $StageDir }
New-Item -ItemType Directory -Force -Path $StageDir | Out-Null
Copy-Item -Path $ExePath -Destination $StageDir -Force
Copy-Item -Path (Join-Path $Root "LICENSE") -Destination $StageDir -Force
Copy-Item -Path (Join-Path $Root "README.md") -Destination $StageDir -Force
Copy-Item -Path (Join-Path $Root "extension") -Destination (Join-Path $StageDir "extension") -Recurse -Force

& windeployqt --qmldir (Join-Path $Root "src") (Join-Path $StageDir "simple-download-manager.exe")
if ($LASTEXITCODE -ne 0) { throw "windeployqt failed" }

$ZipOut = Join-Path $Root "build\simple-download-manager-$Version-win64.zip"
if (Test-Path $ZipOut) { Remove-Item -Force $ZipOut }
Compress-Archive -Path $StageDir -DestinationPath $ZipOut -Force
Write-Output "Created portable archive: $ZipOut"

$Iscc = Get-Command iscc -ErrorAction SilentlyContinue
if (-not $Iscc -and (Test-Path "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe")) {
    $Iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe"
}
if ($Iscc) {
    & $Iscc "/DAppVersion=$Version" "/DStageDir=$StageDir" "/DOutDir=$(Join-Path $Root 'build')" (Join-Path $PSScriptRoot "installer.iss")
    if ($LASTEXITCODE -ne 0) { throw "Inno Setup build failed" }
}
