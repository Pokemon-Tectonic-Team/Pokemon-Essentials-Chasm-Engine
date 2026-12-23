Extra tools for developing the game.

- `extendtext.exe` makes RPG Maker XP's Show Text and Script boxes bigger. Run
  it while one of those boxes is open. See `extendtext.txt`.
- `animmaker.exe` turns sprites into RPG Maker XP animations. See
  `animmaker.txt`.
- `rxmap/` stores maps and other tracked data files in git as text, explained
  below.

# rxmap

RPG Maker XP usually stores maps as binary files, which can't have their changes
properly tracked and merged in git. rxmap automatically converts between this
format and a more useful text one, so the maps are rxdata files when the game
needs them, but text in git. It does the same for the other tracked data files:
every `.rxdata` file in `Data` that git tracks and the game doesn't build from
other sources. Those are common events (`CommonEvents.rxdata`), the map tree
(`MapInfos.rxdata`), tilesets (`Tilesets.rxdata`), the project's settings and
switch and variable names (`System.rxdata`), the battle animations
(`PkmnAnimations.rxdata`) and the animations events show on the map
(`Animations.rxdata`). Everything below about maps applies to them too.

The sole exception is `Scripts.rxdata`. This loads before any other game code,
so we can't make the game handle any issues with the conversion. As such, it's
suggested to keep edits to the Scripts library in RPG Maker XP minimal, doing as
much as possible through plugins instead - which is already the project's normal
approach.

## Setup

The first time you rin the game in debug on Windows or Linux will automatically
install rxmap into your copy of the git repo, as well as convert the maps which
will have been originally cloned as text. This will cause a pause when loading
the Chasm Game Processing plugin. From then on, the conversion will happen
automatically when you pull and push map files. Make sure to perform a debug
launch after your first clone before you try to edit maps in RPG Maker XP.

### Mac

The game runs on a Mac only in Wine, where git can't run the Windows launcher,
so the debug launch doesn't install anything. Set the filter up by hand instead,
from the root of the clone:

1. Install Ruby 3.1 or newer, for example with `brew install ruby`. macOS's own
   Ruby is too old.
2. Copy the converter and the hook into the git folder. Repeat this step
   whenever `Tools/rxmap/` changes (which shouldn't be often).

    ```sh
    cp Tools/rxmap/rxmap.rb .git/rxmap.rb
    cp Tools/rxmap/post-commit .git/rxmap-post-commit
    ```

3. Point git at the converter, using the full path to your Ruby:

    ```sh
    git config filter.rxmap.process "/opt/homebrew/opt/ruby/bin/ruby --disable=all \"$PWD/.git/rxmap.rb\" process"
    git config filter.rxmap.required true
    ```

4. Add this line to `.git/hooks/post-commit`. If you're creating that file,
   start it with `#!/bin/sh` and make it executable:

    ```sh
    rxmap_hook="$(git rev-parse --git-common-dir)/rxmap-post-commit"; if [ -f "$rxmap_hook" ]; then sh "$rxmap_hook"; fi
    ```

## Resolving a conflict

A map with a conflict is left on disk as text with conflict markers. RMXP shows
it as a blank map. If you edit and save it there, it's overwritten with a nearly
empty map, so resolve it in a text editor or merge tool:

1. Resolve the markers as in any text file, and keep the text valid: each event
   is an `Event <id> "<name>" at <x>,<y>` block, and every tile row in a layer
   is the same length. In common events, each is a `CommonEvent <id> "<name>"`
   block, numbered from 1 with none skipped. In the map tree, each map is a
   `Map <id> "<name>"` line in the order RMXP lists them, indented two spaces
   more than the map it sits under. In tilesets, each is a
   `Tileset <id> "<name>"` block, numbered from 1 with none skipped, and its
   `Passages`, `Priorities` and `TerrainTags` have the same numbered rows of 8.
2. Commit the resolution. The post-commit hook turns the map back into binary.

If the map is still text after the commit, launch the game in debug mode, which
converts it or shows a message box saying why it can't. Restoring the file with
git also converts it: delete it, then discard the deletion.

## Duplicate event and map IDs

Text can't merge two branches that each add an event with the same ID to one
map. Once the markers are resolved, the map has two `Event <id>` blocks, and the
converter refuses it with "event <id> appears twice". Give one of the events an
ID the map doesn't use. Then update anything that refers to the old ID, such as
move routes, conditional branches and script calls in this map's events.

Two branches each adding a new map with the same number is the same problem for
the whole file. Move one branch's map to an unused number before merging. If
it's already merged, the map tree is refused with "map <id> appears twice".

Two branches each filling the same common event slot conflict there too. Once
resolved, the slots must still run 1, 2, 3 and so on: renumber one common event
to the next free slot, and update the Call Common Event commands that use it.
Tileset slots work the same way, but a tileset is used by each map's
`tileset_id` instead.

## Moving a game built on the engine to rxmap

A fork of the engine that predates the introduction of rxmap will have to take a
one-time migration process to resolve conflicts when syncing. I've endeavoured
to make this as simple as I can on your end.

You'll have to avoid the Sync button on GitHub, which won't work, and instead
perform the merge in GitHub Desktop.

1. Before merging, make sure your local copy of the repo is clean and up to
   date - commit or stash any work in progress, and pull.
2. Choose Branch, then Merge into current branch, pick `upstream/main` and
   merge. GitHub Desktop reports conflicts in the data files. Close that dialog
   without aborting the merge.
3. Launch the game in debug mode. This automatically handles much of the
   transition, converting the conflicting files to text and resolving any
   changes from Engine. Wait for the game to reach its title screen, then close
   it.
4. Back in GitHub Desktop, the conflicts should be gone. Commit the merge, then
   push.

From then on, Sync works again, and everything should work like it does on
Engine: New contributors set up with a single debug launch and map changes are
tracked as text.

### Troubleshooting

If the launch shows a message box naming a file it couldn't merge, both sides
changed the same part of it. Abort the merge in GitHub Desktop and start it
again - rxmap is already installed from the first try, so now everything will be
text and you can follow the usual process from "Resolving a conflict" above.
