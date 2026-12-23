<#
.SYNOPSIS
    Builds the install and patch release zips, replacing "Chasm Zipper.jar".

.DESCRIPTION
    Bumps GAME_VERSION/DEV_VERSION, launches a PBS
    debug compile and waits for you to confirm it finished (Game.exe's debug
    console can't be captured reliably, see Invoke-GameCompile), tags the
    release, and produces both zips with forward-slash zip entry paths (so
    they extract correctly on Linux). All steps run by default; pass one or
    more -Only<Step> switches to isolate just those steps (e.g. to resume
    after a failure partway through, or to test one step). -DryRun logs
    every action without touching the repo or filesystem. The selected
    steps' prerequisites (Game.exe, git, the diff-base tag, etc.) are all
    checked before any step runs, dry run included. The one exception is
    maps left as text by git: when the Compile step runs, its debug boot
    converts them, so they are checked after it instead. Before the zips,
    it sets System's magic_number from the version, so that saves reload
    their map on the new data.

    This script is intentionally dependency-free so any dev can run it with
    nothing but PowerShell. Publishing the built zips (Drive upload, etc.)
    is a separate step -- see Publish-Release.ps1.

.PARAMETER Version
    Release version in X.Y.Z form, e.g. 3.2.4.

.PARAMETER GameTitle
    Display name used in zip filenames. Defaults to GameTitle in
    release.config.psd1, or release.defaults.psd1 without one.

.EXAMPLE
    ./Zip-Release.ps1 -Version 3.2.4
.EXAMPLE
    ./Zip-Release.ps1 -Version 3.2.4 -DryRun
.EXAMPLE
    ./Zip-Release.ps1 -Version 3.2.4 -OnlyInstallZip -OnlyPatchZip
#>
param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^\d+\.\d+\.\d+$')]
    [string]$Version,

    [string]$GameTitle,

    [switch]$Dev,

    [switch]$OnlyVersionBump,
    [switch]$OnlyCompile,
    [switch]$OnlyInstallZip,
    [switch]$OnlyPatchZip,
    [switch]$OnlyTag,

    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$BuildFilesDir = $PSScriptRoot
$RepoRoot = Split-Path -Parent $BuildFilesDir
$OutputDir = Join-Path $BuildFilesDir "Releases"

. (Join-Path $BuildFilesDir "ReleaseConfig.ps1")
$config = Get-ReleaseConfig $BuildFilesDir
if (-not $GameTitle) { $GameTitle = $config.GameTitle }

$versionParts = $Version.Split('.')
$major = [int]$versionParts[0]
$minor = [int]$versionParts[1]
$patch = [int]$versionParts[2]
$tagName = "v$Version"

$installZipName = "$GameTitle $Version.zip"
$patchZipName = "$GameTitle $major.$minor -- Patch $patch.zip"
$installZipPath = Join-Path $OutputDir $installZipName
$patchZipPath = Join-Path $OutputDir $patchZipName

$settingsPath = Join-Path $RepoRoot "Plugins/_Settings/GameSettings.rb"
$gameVersionPattern = 'GAME_VERSION\s*=\s*"[^"]*"'
$devVersionPattern = 'DEV_VERSION\s*=\s*(true|false)'
$gameExePath = Join-Path $RepoRoot "Game.exe"
$installFilesListPath = Join-Path $BuildFilesDir "install_files.txt"

$OnlySteps = @{
    VersionBump = $OnlyVersionBump
    Compile     = $OnlyCompile
    InstallZip  = $OnlyInstallZip
    PatchZip    = $OnlyPatchZip
    Tag         = $OnlyTag
}
$AnyOnlySet = @($OnlySteps.Values) -contains $true

function Test-StepEnabled([string]$Name) {
    if ($AnyOnlySet) { return $OnlySteps[$Name] }
    return $true
}

function Write-Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Write-DryRun($msg) { Write-Host "[DryRun] $msg" -ForegroundColor Yellow }

function Test-ZipStepEnabled { (Test-StepEnabled 'InstallZip') -or (Test-StepEnabled 'PatchZip') }

# Git stores the tracked data files as text (see MapFilter.rb). A debug boot
# converts any the checkout left as text, but the zips take Data/ as it is on
# disk, so they must not be built while one still lacks the Marshal header.
function Get-TextMaps {
    $dataDir = Join-Path $RepoRoot "Data"
    if (-not (Test-Path $dataDir)) { return @() }
    # The tracked data files, which MapFilter::FILTERED_NAME names
    $maps = Get-ChildItem $dataDir -File | Where-Object { $_.Name -match '^(Map\d+|CommonEvents|MapInfos|Tilesets|System|PkmnAnimations|Animations)\.rxdata$' }
    foreach ($map in $maps) {
        $stream = [System.IO.File]::OpenRead($map.FullName)
        try {
            $header = [byte[]]::new(2)
            $read = $stream.Read($header, 0, 2)
        }
        finally { $stream.Dispose() }
        if ($read -lt 2 -or $header[0] -ne 4 -or $header[1] -ne 8) { $map.Name }
    }
}

function Format-TextMaps([string[]]$Names) {
    $shown = ($Names | Select-Object -First 5) -join ', '
    if ($Names.Count -gt 5) { $shown += ", and $($Names.Count - 5) more" }
    return "$($Names.Count) file(s) in Data/ are stored as text, not RMXP data: $shown."
}

function Assert-MapsConverted {
    if (-not (Test-ZipStepEnabled)) { return }
    $textMaps = @(Get-TextMaps)
    if ($textMaps.Count -gt 0) {
        throw "$(Format-TextMaps $textMaps) The compile's debug boot should have converted them; resolve any conflicted file it reported, then rerun with -OnlyInstallZip -OnlyPatchZip -OnlyTag."
    }
}

# The release's magic_number: FNV-1a over the version, kept to 30 bits as
# rxmap.rb's text_hash is, so that Marshal writes a plain integer. A save
# records the number, and Game.load_map reloads its map when the data's differs.
# Git's text for System leaves it out, so a release must change it itself; from
# the version, a rerun for one release writes the same number.
function Get-ReleaseMagicNumber {
    [uint64]$hash = 2166136261
    foreach ($byte in [System.Text.Encoding]::UTF8.GetBytes($Version)) {
        # 0xFFFFFFFF alone would be the int -1, a mask of nothing
        $hash = (($hash -bxor $byte) * 16777619) -band [uint64]4294967295
    }
    return [int]($hash -band 0x3FFFFFFF)
}

# Marshal's encoding of a non-negative integer below 2**30: the byte n + 5 up
# to 122, else a byte count and the little-endian bytes.
function ConvertTo-MarshalInteger([int]$Value) {
    if ($Value -eq 0) { return [byte[]]@(0) }
    if ($Value -le 122) { return [byte[]]@($Value + 5) }
    $bytes = [System.Collections.Generic.List[byte]]::new()
    while ($Value -gt 0) { $bytes.Add($Value -band 0xFF); $Value = $Value -shr 8 }
    $bytes.Insert(0, $bytes.Count)
    return $bytes.ToArray()
}

# Writes the release's magic_number into Data/System.rxdata in place, splicing
# the bytes after its one :@magic_number so that nothing else changes.
function Set-SystemMagicNumber {
    $systemPath = Join-Path $RepoRoot "Data/System.rxdata"
    $value = Get-ReleaseMagicNumber
    if ($DryRun) { Write-DryRun "Would set magic_number in $systemPath to $value"; return }
    Write-Step "Setting System's magic_number to $value"

    $data = [System.IO.File]::ReadAllBytes($systemPath)
    # Latin-1 maps each byte to one char, so string offsets are byte offsets
    $latin1 = [System.Text.Encoding]::GetEncoding(28591)
    $text = $latin1.GetString($data)
    $marker = ":$([char]0x12)@magic_numberi"
    $at = $text.IndexOf($marker, [System.StringComparison]::Ordinal)
    if ($at -lt 0 -or $at -ne $text.LastIndexOf($marker, [System.StringComparison]::Ordinal)) {
        throw "Could not find one integer magic_number in $systemPath."
    }
    $start = $at + $marker.Length
    # The old integer's first byte, signed: -4 to 4 but 0 is a byte count
    $lead = [int]$data[$start]
    if ($lead -gt 127) { $lead -= 256 }
    $oldLength = if ($lead -eq 0 -or [Math]::Abs($lead) -gt 4) { 1 } else { 1 + [Math]::Abs($lead) }

    $stamped = [System.Collections.Generic.List[byte]]::new($data)
    $stamped.RemoveRange($start, $oldLength)
    $stamped.InsertRange($start, [byte[]](ConvertTo-MarshalInteger $value))
    [System.IO.File]::WriteAllBytes($systemPath, $stamped.ToArray())
}

function Assert-Prerequisites {
    # Windows PowerShell 5.1 turns redirected native stderr into a terminating
    # error under 'Stop'; a failing check must be collected, not thrown.
    $ErrorActionPreference = 'Continue'
    $problems = [System.Collections.Generic.List[string]]::new()
    $needsGit = (Test-StepEnabled 'PatchZip') -or (Test-StepEnabled 'Tag')
    $hasGit = [bool](Get-Command git -ErrorAction SilentlyContinue)
    if ($needsGit -and -not $hasGit) { $problems.Add("git not found on PATH.") }

    if (Test-StepEnabled 'VersionBump') {
        if (-not (Test-Path $settingsPath)) {
            $problems.Add("GameSettings.rb not found at $settingsPath")
        }
        else {
            $content = Get-Content $settingsPath -Raw
            if ($content -notmatch $gameVersionPattern -or $content -notmatch $devVersionPattern) {
                $problems.Add("Could not find the GAME_VERSION and DEV_VERSION lines in $settingsPath")
            }
        }
    }

    if ((Test-StepEnabled 'Compile') -and -not (Test-Path $gameExePath)) {
        $problems.Add("Game.exe not found at $gameExePath")
    }

    if ((Test-ZipStepEnabled) -and -not (Test-Path $installFilesListPath)) {
        $problems.Add("install_files.txt not found at $installFilesListPath")
    }

    if ((Test-ZipStepEnabled) -and -not (Test-Path (Join-Path $RepoRoot "Data/System.rxdata"))) {
        $problems.Add("Data/System.rxdata not found, so its magic_number can't be set.")
    }

    # With Compile enabled, its debug boot converts text maps; Assert-MapsConverted checks after it.
    if ((Test-ZipStepEnabled) -and -not (Test-StepEnabled 'Compile')) {
        $textMaps = @(Get-TextMaps)
        if ($textMaps.Count -gt 0) {
            $problems.Add("$(Format-TextMaps $textMaps) Launch the game in debug mode to convert them, or include the Compile step.")
        }
    }

    if ((Test-StepEnabled 'PatchZip') -and $hasGit) {
        $existingTags = @(git -C $RepoRoot tag -l | Where-Object { $_ -match '^v?\d+\.\d+\.\d+$' })
        $baseVersion = if ($patch -gt 0) { "$major.$minor.0" } else { "$major.$($minor - 1).0" }
        $script:baseTag = @("v$baseVersion", $baseVersion) | Where-Object { $existingTags -contains $_ } | Select-Object -First 1
        if (-not $script:baseTag) {
            $problems.Add("Diff-base tag 'v$baseVersion' (or '$baseVersion') for the patch zip not found. Existing tags: $(if ($existingTags) { $existingTags -join ', ' } else { '(none)' }). To build without a patch zip, run Zip-Release-No-Patch.bat, or pass -OnlyVersionBump -OnlyCompile -OnlyInstallZip -OnlyTag.")
        }
    }

    if ((Test-StepEnabled 'Tag') -and $hasGit) {
        git -C $RepoRoot rev-parse --verify --quiet "refs/tags/$tagName" | Out-Null
        if ($LASTEXITCODE -eq 0) { $problems.Add("Tag $tagName already exists.") }
        if (@(git -C $RepoRoot remote) -notcontains 'origin') { $problems.Add("No 'origin' remote to push tag $tagName to.") }
    }

    if ($problems.Count -gt 0) {
        foreach ($problem in $problems) { Write-Host "  - $problem" -ForegroundColor Red }
        throw "Can't start the release: $($problems.Count) prerequisite(s) missing, listed above."
    }
}

function Update-GameVersion {
    $devValue = if ($Dev) { 'true' } else { 'false' }

    if ($DryRun) {
        Write-DryRun "Would set GAME_VERSION = `"$Version`" and DEV_VERSION = $devValue in $settingsPath"
    }
    else {
        $content = Get-Content $settingsPath -Raw
        $content = $content -replace $gameVersionPattern, "GAME_VERSION = `"$Version`""
        $content = $content -replace $devVersionPattern, "DEV_VERSION  = $devValue"
        Set-Content -Path $settingsPath -Value $content -NoNewline
    }
}

function Invoke-GameCompile {
    if (-not (Test-StepEnabled 'Compile')) { Write-Step "Skipping PBS compile"; return }
    if ($DryRun) { Write-DryRun "Would launch Game.exe debug compile and wait for manual confirmation"; return }

    Write-Step "Launching Game.exe debug compile..."

    # Game.exe's debug console is its own AllocConsole window; redirecting stdout from here
    # is unreliable (output never arrives, and it can crash the game with EBADF), so launch
    # it exactly like "Debug Game With PBS Compile.bat" does and confirm manually instead.
    $proc = Start-Process -FilePath $gameExePath -ArgumentList "debug", "compile" -WorkingDirectory $RepoRoot -PassThru

    Write-Host ""
    $response = Read-Host "Press Enter once the compile finished successfully (or type 'n' to abort)"
    if ($response -match '^(n|no)$') {
        if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
        throw "PBS compile aborted by user."
    }

    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
    Write-Step "Compile confirmed."
}

function Get-NanaZipConsolePath {
    $cmd = Get-Command 'NanaZipC.exe' -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function New-ZipWithNanaZip {
    param([string[]]$Paths, [string]$OutputZipPath, [string]$NanaZipPath)

    $listFile = [System.IO.Path]::GetTempFileName()
    Push-Location $RepoRoot
    try {
        Set-Content -Path $listFile -Value $Paths -Encoding UTF8
        & $NanaZipPath a -tzip -mmt -y -scsUTF-8 "$OutputZipPath" "@$listFile" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "NanaZip exited with code $LASTEXITCODE" }
    }
    finally {
        Pop-Location
        Remove-Item $listFile -Force -ErrorAction SilentlyContinue
    }
}

function New-ZipWithDotNet {
    param([string[]]$Paths, [string]$OutputZipPath)

    $files = foreach ($relPath in $Paths) {
        $fullPath = Join-Path $RepoRoot $relPath
        if (Test-Path $fullPath -PathType Container) { Get-ChildItem -Path $fullPath -Recurse -File | ForEach-Object FullName }
        else { $fullPath }
    }

    $zip = [System.IO.Compression.ZipFile]::Open($OutputZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($file in $files) {
            $entryName = $file.Substring($RepoRoot.Length + 1) -replace '\\', '/'
            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file, $entryName, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
        }
    }
    finally {
        $zip.Dispose()
    }
}

function New-ZipFromRelativePaths {
    param([string[]]$Paths, [string]$OutputZipPath)

    if (Test-Path $OutputZipPath) { Remove-Item $OutputZipPath -Force }

    $existingPaths = @()
    foreach ($relPath in $Paths) {
        if (Test-Path (Join-Path $RepoRoot $relPath)) { $existingPaths += $relPath }
        else { Write-Warning "Path not found, skipping: $relPath" }
    }

    $nanaZipPath = Get-NanaZipConsolePath
    if ($nanaZipPath) {
        Write-Step "Using NanaZip ($nanaZipPath) for faster multi-threaded compression"
        New-ZipWithNanaZip -Paths $existingPaths -OutputZipPath $OutputZipPath -NanaZipPath $nanaZipPath
    }
    else {
        New-ZipWithDotNet -Paths $existingPaths -OutputZipPath $OutputZipPath
    }
}

function Get-PatchFileList {
    param([string]$BaseTag)

    $installEntries = Get-Content $installFilesListPath | Where-Object { $_.Trim() -ne '' }
    $installEntryPattern = ($installEntries | ForEach-Object { [regex]::Escape($_) }) -join '|'
    # Only files under an install_files.txt entry are shippable; without this filter,
    # a raw git diff pulls in dev-only paths like .github/
    $installFilter = "^($installEntryPattern)(/|$)"

    $diffFiles = git -C $RepoRoot diff --name-only "$BaseTag" HEAD |
    Where-Object {
        $_ -and (Test-Path (Join-Path $RepoRoot $_)) -and
        $_ -match $installFilter -and
        $_ -notmatch '^Plugins/' -and
        $_ -notmatch '^Data/'
    }
    # Plugins/ and Data/ are included wholesale rather than via diff: both contain
    # gitignored files (e.g. Data/PluginScripts.rxdata) that a git diff can't see.
    return @($diffFiles) + @('Plugins') + @('Data') | Select-Object -Unique
}

function New-ReleaseTag {
    if (-not (Test-StepEnabled 'Tag')) { Write-Step "Skipping git tag"; return }
    if ($DryRun) { Write-DryRun "Would create and push tag $tagName"; return }
    Write-Step "Tagging release: $tagName"
    git -C $RepoRoot tag $tagName
    if ($LASTEXITCODE -ne 0) { throw "git tag $tagName failed (exit $LASTEXITCODE)" }
    git -C $RepoRoot push origin $tagName
    if ($LASTEXITCODE -ne 0) { throw "Pushing tag $tagName to origin failed (exit $LASTEXITCODE). The tag exists locally; push it with 'git push origin $tagName' once fixed." }
}

# ---- main ----

Write-Step "Releasing $GameTitle $Version (tag $tagName)$(if ($Dev) { ' [DEV]' })"

Assert-Prerequisites

if (-not (Test-StepEnabled 'VersionBump')) { Write-Step "Skipping version bump" } else { Update-GameVersion }

Invoke-GameCompile

if (-not $DryRun -and (Test-StepEnabled 'Compile')) { Assert-MapsConverted }

if (Test-ZipStepEnabled) { Set-SystemMagicNumber }

if (-not $DryRun) { New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null }

if (-not (Test-StepEnabled 'InstallZip')) {
    Write-Step "Skipping install zip"
}
else {
    $installPaths = Get-Content $installFilesListPath | Where-Object { $_.Trim() -ne '' }
    if ($DryRun) {
        Write-DryRun "Would create install zip '$installZipName' from $($installPaths.Count) entries in install_files.txt"
    }
    else {
        Write-Step "Building install zip: $installZipName"
        New-ZipFromRelativePaths -Paths $installPaths -OutputZipPath $installZipPath
    }
}

if (-not (Test-StepEnabled 'PatchZip')) {
    Write-Step "Skipping patch zip"
}
else {
    $patchFiles = Get-PatchFileList -BaseTag $baseTag
    if ($DryRun) {
        Write-DryRun "Would create patch zip '$patchZipName' diffing against $baseTag ($($patchFiles.Count) entries, Plugins/ and Data/ included wholesale)"
    }
    else {
        Write-Step "Building patch zip: $patchZipName (diff base: $baseTag)"
        New-ZipFromRelativePaths -Paths $patchFiles -OutputZipPath $patchZipPath
    }
}

New-ReleaseTag

Write-Step "Done."
