# Engine defaults for Zip-Release.ps1 and Publish-Release.ps1. Don't edit:
# put your game's values in release.config.psd1 next to this file.
# Publish steps left empty are skipped.
@{
    GameTitle        = 'Your Game Name Here'

    # For uploading to Google Drive, only needed for Publish-Release

    # Drive folder ID from its share link; the remote is set up with
    # `rclone config`.
    DriveFolderId    = ''
    RcloneRemote     = 'gdrive'

    # Runs deploy_cableclub.ps1 -Live.
    DeployCableClub  = $false

    # Below this point is only needed for the tools website

    # A file with `const PUBLIC_VERSION_COMMIT = "<sha>";`, repinned to each
    # release tag.
    VersionPinRepo   = ''
    VersionPinFile   = ''

    # Triggered in order, each awaited before the next:
    #   @( @{ Repo = 'owner/data'; Workflow = 'build.yml' }, ... )
    WebsiteWorkflows = @()
}
