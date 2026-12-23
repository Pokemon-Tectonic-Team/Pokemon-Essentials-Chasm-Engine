# Build files

Two scripts here. `Zip-Release.ps1` is intended to be simple and portable,
replacing the Chasm Zipper. It should work on any Windows machine without
further setup. If you're not comfortable with the command line, you can double
click `Zip-Release.bat` to run it.

`Publish-Release` is more complex and requires setup, and handles things like
uploading to Google Drive and updating the public version list. Each of its
steps is skipped until its settings are filled in.

## Setting up for your game

Both scripts read their settings from `release.defaults.psd1`, with
`release.config.psd1` laid over it. Don't edit the defaults file: put only the
settings your game changes into `release.config.psd1`, so engine updates never
conflict with them. The defaults file explains each setting. The game title is
the minimum to set.

The files shipped in the install zip are listed in `install_files.txt`. The
patch zip ships whichever of those files changed since the last minor release's
tag. For a game's first release, which has no such tag, run
`Zip-Release-No-Patch.bat` instead to skip the patch zip.
