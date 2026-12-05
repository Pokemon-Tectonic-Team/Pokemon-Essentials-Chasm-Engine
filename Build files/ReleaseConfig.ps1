# Dot-sourced by Zip-Release.ps1 and Publish-Release.ps1.

# Returns release.defaults.psd1 with release.config.psd1's keys laid over it.
function Get-ReleaseConfig([string]$Dir) {
    $config = Import-PowerShellDataFile (Join-Path $Dir 'release.defaults.psd1')
    $overridePath = Join-Path $Dir 'release.config.psd1'
    if (Test-Path $overridePath) {
        $override = Import-PowerShellDataFile $overridePath
        foreach ($key in $override.Keys) {
            if (-not $config.ContainsKey($key)) {
                throw "Unknown key '$key' in $overridePath. Valid keys are listed in release.defaults.psd1."
            }
            # Without this, DeployCableClub = 'false' would read as true.
            $expected = $config[$key].GetType()
            if ($override[$key] -isnot $expected) {
                throw "'$key' in $overridePath should be a $($expected.Name), like its default in release.defaults.psd1."
            }
            $config[$key] = $override[$key]
        }
    }
    return $config
}
