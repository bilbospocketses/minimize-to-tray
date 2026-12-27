#Requires -Version 5.1
<#
.SYNOPSIS
    Build the minimize-to-tray Velopack release.

.DESCRIPTION
    Three-stage build, all from vendored / project-pinned tools:
      1. Ahk2Exe compiles minimize-to-tray.ahk into a self-contained Windows .exe
         bundling the AutoHotkey v2 runtime stub and embedding the app icon + png.
      2. dotnet publishes updater-helper as a self-contained single-file .exe.
      3. dotnet vpk pack bundles both, with the license texts, into a Velopack
         Setup.exe + .nupkg, and check-notices.ps1 looks at the packages.

    All build-time binaries are vendored under dependencies/ or pinned in
    dotnet-tools.json (vpk). No system PATH dependency, no AutoHotkey install
    required. Per the project's Local-Dependencies-Only policy: a fresh clone
    can build this repo.

    PowerShell 5.1 compatible -- runs on stock Windows 10/11 without requiring
    pwsh 7+ installation.

.PARAMETER Version
    The release version stamped into the Velopack package and updater-helper.
    It must equal the APP_VERSION constant in minimize-to-tray.ahk: the main
    exe's file and product version come from APP_VERSION, and the build stops
    when they do not match this value. So a -Version different from
    APP_VERSION fails the build; to release, change both (and add a CHANGELOG
    section for the version).

.PARAMETER SkipHelper
    Skip the updater-helper publish step and reuse the helper the last full build
    left in updater-helper/bin/publish (useful for iterating on AHK changes).

.NOTES
    Output (dist/): minimize-to-tray-win-Setup.exe + minimize-to-tray-win-Portable.zip
    + minimize-to-tray-<version>-full.nupkg + RELEASES + releases.win.json + assets.win.json
    + AutoHotkey-<version>-source.zip.
#>

[CmdletBinding()]
param(
    [string]$Version = '1.0.39',
    [switch]$SkipHelper
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# ---- Paths -----------------------------------------------------------------
$repoRoot   = $PSScriptRoot
$srcAhk     = Join-Path $repoRoot 'minimize-to-tray.ahk'
$icon       = Join-Path $repoRoot 'assets\app.ico'
$png        = Join-Path $repoRoot 'assets\app.png'
$helperProj = Join-Path $repoRoot 'updater-helper\UpdaterHelper.csproj'
$distDir    = Join-Path $repoRoot 'dist'
$stagingDir = Join-Path $distDir  'staging'

# Vendored Ahk2Exe + AHK runtime
$ahkVer  = 'v2.0.35'
$a2eVer  = 'v1.1.37.02a2'
$ahkStub = Join-Path $repoRoot "dependencies\autohotkey\$ahkVer\AutoHotkey64.exe"
$ahk2exe = Join-Path $repoRoot "dependencies\autohotkey\ahk2exe\$a2eVer\Ahk2Exe.exe"

# License texts, and the source of the bundled AutoHotkey, which each release carries
$licenseFile  = Join-Path $repoRoot 'LICENSE'
$noticesFile  = Join-Path $repoRoot 'THIRD-PARTY-NOTICES.md'
$checkNotices = Join-Path $repoRoot 'check-notices.ps1'
$pinTable     = Join-Path $repoRoot 'dependencies\README.md'
$ahkSrcName   = "AutoHotkey-$($ahkVer.TrimStart('v'))-source.zip"
$ahkSource    = Join-Path $repoRoot "dependencies\autohotkey\$ahkVer\$ahkSrcName"

# Velopack package metadata
$packId    = 'minimize-to-tray'
$packTitle = 'minimize-to-tray'
$packAuth  = 'Jamie Chapman'

# ---- Sanity checks ---------------------------------------------------------
foreach ($f in @($srcAhk, $icon, $png, $helperProj, $ahkStub, $ahk2exe, $licenseFile, $noticesFile, $checkNotices, $pinTable, $ahkSource)) {
    if (-not (Test-Path -LiteralPath $f)) {
        throw "Missing required file: $f"
    }
}

# The source of AutoHotkey must be the pinned one: its row in dependencies/README.md has the sum.
$pin = [regex]::Match([System.IO.File]::ReadAllText($pinTable), "(?m)^\|[^\r\n]*/$([regex]::Escape($ahkSrcName))\)[^\r\n]*``([0-9a-f]{64})``")
if (-not $pin.Success) {
    throw "$pinTable has no row with a SHA256 for $ahkSrcName."
}
$ahkSourceSum = (Get-FileHash -LiteralPath $ahkSource -Algorithm SHA256).Hash
if ($ahkSourceSum -ne $pin.Groups[1].Value) {
    throw "$ahkSource has SHA256 $ahkSourceSum, not the one in $pinTable."
}

# Clean dist/
if (Test-Path -LiteralPath $distDir) {
    Remove-Item -Recurse -Force -LiteralPath $distDir
}
New-Item -ItemType Directory -Force -Path $stagingDir | Out-Null

# ---- Stage 1: Ahk2Exe ------------------------------------------------------
$mainExeName = "minimize-to-tray.exe"
$mainExePath = Join-Path $stagingDir $mainExeName

Write-Host ''
Write-Host ('[1/3] Ahk2Exe -> ' + $mainExeName)
Write-Host ('      src   : ' + $srcAhk)
Write-Host ('      icon  : ' + $icon)
Write-Host ('      base  : ' + $ahkStub)

# Ahk2Exe is a GUI subsystem app; PowerShell's `&` doesn't reliably set
# $LASTEXITCODE for GUI processes. Use Start-Process -Wait -PassThru for a
# deterministic ExitCode, then also verify the output file exists as a backstop.
# Start-Process does not quote array elements, so a path with a space needs its own quotes.
$ahkArgs = @('/silent', '/in', "`"$srcAhk`"", '/out', "`"$mainExePath`"", '/icon', "`"$icon`"", '/base', "`"$ahkStub`"")
$proc = Start-Process -FilePath $ahk2exe -ArgumentList $ahkArgs -Wait -PassThru -NoNewWindow
if ($proc.ExitCode -ne 0) {
    throw "Ahk2Exe failed with exit code $($proc.ExitCode)"
}
if (-not (Test-Path -LiteralPath $mainExePath)) {
    throw "Ahk2Exe reported success but $mainExePath does not exist."
}
$mainSizeKB = [math]::Round((Get-Item -LiteralPath $mainExePath).Length / 1KB, 1)
Write-Host ('      built : ' + $mainSizeKB + ' KB')

# The exe's file and product version must be the app's release version ($Version),
# not the AutoHotkey runtime's (the /base stub's own version info, e.g. 2.0.35).
# Accepts $Version itself or $Version padded with trailing .0 parts (1.0.33.0).
$mainVerInfo  = (Get-Item -LiteralPath $mainExePath).VersionInfo
$versionRegex = '^' + [regex]::Escape($Version) + '(\.0)*$'
foreach ($field in @('FileVersion', 'ProductVersion')) {
    $actual = [string]$mainVerInfo.$field
    if ($actual -notmatch $versionRegex) {
        throw "$mainExeName $field is '$actual', expected '$Version'. The ;@Ahk2Exe-SetVersion directive after APP_VERSION in minimize-to-tray.ahk sets it from APP_VERSION, which must equal build.ps1's `$Version."
    }
}
Write-Host ('      version : ' + $mainVerInfo.FileVersion + ' (file), ' + $mainVerInfo.ProductVersion + ' (product)')

# Every file the script names in a FileInstall must be inside the exe. Ahk2Exe embeds one only
# when its line STARTS with FileInstall, and says nothing about one it skipped.
$exeText = [System.Text.Encoding]::Unicode.GetString([System.IO.File]::ReadAllBytes($mainExePath))
$embedded = @([regex]::Matches([System.IO.File]::ReadAllText($srcAhk), 'FileInstall\(\s*"([^"]+)"') | ForEach-Object { $_.Groups[1].Value })
if ($embedded.Count -eq 0) {
    throw "No FileInstall found in $srcAhk, so the check for embedded files has nothing to check."
}
foreach ($file in $embedded) {
    # The resource is named after the path, in capitals.
    if ($exeText.IndexOf($file.ToUpperInvariant(), [System.StringComparison]::Ordinal) -lt 0) {
        throw "$mainExeName does not contain $file. In minimize-to-tray.ahk its FileInstall must be the first word on the line."
    }
}
Write-Host ('      embedded: ' + ($embedded -join ', '))

# ---- Stage 2: dotnet publish updater-helper --------------------------------
$helperExeName = 'updater-helper.exe'
$helperOutDir  = Join-Path $stagingDir '_helper_publish'
$helperExePath = Join-Path $stagingDir $helperExeName

if ($SkipHelper.IsPresent) {
    Write-Host ''
    Write-Host '[2/3] Skipping updater-helper publish (--SkipHelper)'
    # Try to reuse the previous build under updater-helper/bin/publish
    $existing = Join-Path $repoRoot 'updater-helper\bin\publish\updater-helper.exe'
    if (-not (Test-Path -LiteralPath $existing)) {
        throw "SkipHelper set but no previous build at $existing. Run without -SkipHelper first."
    }
    Copy-Item $existing $helperExePath -Force
} else {
    Write-Host ''
    Write-Host ('[2/3] dotnet publish -> ' + $helperExeName)

    Push-Location $repoRoot
    try {
        # Stamp the helper assembly version from $Version so it always matches the
        # packaged release (vpk --packVersion) with no manual csproj bump. Overrides
        # the <Version> fallback in UpdaterHelper.csproj.
        & dotnet publish $helperProj -c Release -o $helperOutDir -p:Version=$Version --nologo 2>&1 | ForEach-Object {
            if ($_ -match '^\s*$|^Microsoft \(R\)|^Copyright |^\s*Determining ') {} else { Write-Host "      $_" }
        }
        if ($LASTEXITCODE -ne 0) {
            throw "dotnet publish failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }

    $built = Join-Path $helperOutDir 'updater-helper.exe'
    if (-not (Test-Path -LiteralPath $built)) {
        throw "dotnet publish completed but $built does not exist."
    }
    Copy-Item $built $helperExePath -Force
    # Kept for -SkipHelper
    $reuseDir = Join-Path $repoRoot 'updater-helper\bin\publish'
    New-Item -ItemType Directory -Force -Path $reuseDir | Out-Null
    Copy-Item $built $reuseDir -Force
    # Discard .pdb and the intermediate publish folder
    Remove-Item -Recurse -Force $helperOutDir
}
$helperSizeKB = [math]::Round((Get-Item -LiteralPath $helperExePath).Length / 1KB, 1)
Write-Host ('      built : ' + $helperSizeKB + ' KB')

# ---- License texts ---------------------------------------------------------
# They go into the packages beside the two programs. .NET publishes its own notices for each
# version of its runtime, so they come from the pack of the very runtime that is in the helper.
$dotnetVer     = & $checkNotices -RuntimeOf $helperExePath
$nugetLine     = @(& dotnet nuget locals global-packages --list | Where-Object { $_ -match '^\s*(info\s*:\s*)?global-packages:' })
if ($nugetLine.Count -ne 1) {
    throw 'dotnet does not say where its packages are.'
}
$nugetDir      = ($nugetLine[0] -replace '^.*?global-packages:\s*', '').Trim()
$dotnetNotices = Join-Path $nugetDir "microsoft.netcore.app.runtime.win-x64\$dotnetVer\THIRD-PARTY-NOTICES.TXT"
if (-not (Test-Path -LiteralPath $dotnetNotices)) {
    throw "The notices of .NET $dotnetVer, which is in $helperExeName, are not at $dotnetNotices."
}
Copy-Item -LiteralPath $licenseFile, $noticesFile -Destination $stagingDir
Copy-Item -LiteralPath $dotnetNotices -Destination (Join-Path $stagingDir "THIRD-PARTY-NOTICES-DOTNET-$dotnetVer.txt")
Write-Host ('      notices : LICENSE, THIRD-PARTY-NOTICES.md, .NET ' + $dotnetVer)

# ---- Stage 3: vpk pack -----------------------------------------------------
Write-Host ''
Write-Host ('[3/3] vpk pack -> Velopack Setup.exe + bundle')
Write-Host ('      version : ' + $Version)
Write-Host ('      packDir : ' + $stagingDir)
Write-Host ('      mainExe : ' + $mainExeName)
Write-Host ('      icon    : ' + $icon)

# Extract the release notes for $Version from CHANGELOG.md and hand them to vpk via
# --releaseNotes, so Velopack embeds them in the package + releases feed. The in-app
# update dialog reads them back through Velopack's NotesMarkdown. Mirrors tiny11options'
# CI extraction, but lives here because mtt packs inside build.ps1. The temp file is
# written OUTSIDE $stagingDir on purpose -- staging is the --packDir, so anything in it
# would get bundled into the app.
$changelogPath = Join-Path $repoRoot 'CHANGELOG.md'
$changelogText = Get-Content -LiteralPath $changelogPath -Raw -Encoding UTF8
$notesPattern  = "(?ms)^## \[$([regex]::Escape($Version))\][^\n]*\n(.+?)(?=^## \[|\z)"
$notesMatch    = [regex]::Match($changelogText, $notesPattern)
if (-not $notesMatch.Success) {
    throw "No CHANGELOG.md section for version $Version. Expected a '## [$Version] - YYYY-MM-DD' header before building a release."
}
$releaseNotes = $notesMatch.Groups[1].Value.Trim()
$notesFile    = New-TemporaryFile
Set-Content -LiteralPath $notesFile.FullName -Value $releaseNotes -Encoding utf8
Write-Host ('      notes   : ' + $notesFile.FullName + ' (' + (($releaseNotes -split "`n").Count) + ' lines)')

Push-Location $repoRoot
try {
    & dotnet tool restore
    if ($LASTEXITCODE -ne 0) {
        throw "dotnet tool restore failed with exit code $LASTEXITCODE"
    }
    & dotnet vpk pack `
        --packId      $packId `
        --packTitle   $packTitle `
        --packVersion $Version `
        --packAuthors $packAuth `
        --packDir     $stagingDir `
        --mainExe     $mainExeName `
        --icon        $icon `
        --releaseNotes $notesFile.FullName `
        --outputDir   $distDir
    if ($LASTEXITCODE -ne 0) {
        throw "vpk pack failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
    Remove-Item -LiteralPath $notesFile.FullName -Force -ErrorAction SilentlyContinue
}

# Clean the staging folder (no longer needed - vpk has packed everything)
if (Test-Path -LiteralPath $stagingDir) {
    Remove-Item -Recurse -Force -LiteralPath $stagingDir
}

Copy-Item -LiteralPath $ahkSource -Destination $distDir

# ---- Check -----------------------------------------------------------------
& $checkNotices -DistDir $distDir -AhkVersion $ahkVer -DotnetNotices $dotnetNotices

# ---- Report ----------------------------------------------------------------
Write-Host ''
Write-Host '--- Build artifacts in dist/ ---'
Get-ChildItem -LiteralPath $distDir | Sort-Object Name | ForEach-Object {
    $sizeKB = [math]::Round($_.Length / 1KB, 1)
    Write-Host ('  {0,10:N1} KB  {1}' -f $sizeKB, $_.Name)
}
Write-Host ''
Write-Host 'Build complete.'
