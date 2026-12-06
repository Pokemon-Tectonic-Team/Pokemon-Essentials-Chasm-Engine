# Tools

Extra tools for developing the game.

- `extendtext.exe` makes RPG Maker XP's Show Text and Script boxes bigger. Run
  it while one of those boxes is open. See `extendtext.txt`.
- `animmaker.exe` turns sprites into RPG Maker XP animations. See
  `animmaker.txt`.
- `rxmap/` stores maps in git as text, explained below.

## rxmap

RPG Maker XP usually stores maps as binary files, which can't have their changes
properly tracked and merged in git. rxmap automatically converts between this
format and a more useful text one, so the maps are rxdata files when the game
needs them, but text in git.

Running the game in debug will automatically install rxmap into your copy of the
git repo. From then on, the conversion will happen automatically when you pull
and push map files.

It also adds one line to the repo's `post-commit` git hook, keeping anything
already there. After a merge conflict in a map, the map stays text until you
commit the resolution; the hook then turns it back into a map RPG Maker XP can
open.
