# Installs git's filter that stores maps as text (Tools/rxmap/rxmap.rb), on every debug launch, so
# that a fresh clone gets it and a changed converter replaces the old copy. Git shares no config,
# since a filter runs arbitrary code, so each checkout installs its own, with a post-commit hook
# converting maps a commit resolves. Also converts the maps git left as text, reports those it
# can't, and stages those whose text is unchanged. "Map" in names and comments stands for any
# tracked data file (FILTERED_NAME).
module MapFilter
    module_function

    CONVERTER = "Tools/rxmap/rxmap.rb".freeze

    # Each file the filter and its hook run on any platform, by its source relative to the game's
    # folder
    SHARED_FILES = {
        "rxmap.rb"          => CONVERTER,
        "rxmap-post-commit" => "Tools/rxmap/post-commit",
    }.freeze

    # Each platform's launcher, first, and the game's Ruby libraries it finds beside itself
    LAUNCHER_FILES = {
        windows: {
            "rxmap.exe"              => "Tools/rxmap/rxmap.exe",
            "x64-msvcrt-ruby310.dll" => "x64-msvcrt-ruby310.dll",
        }.freeze,
        linux: {
            "rxmap"          => "Tools/rxmap/rxmap",
            "libruby.so.3.1" => "lib64/libruby.so.3.1",
            "libcrypt.so.1"  => "lib64/libcrypt.so.1",
        }.freeze,
    }.freeze

    # The line the post-commit hook gets, which runs the copied hook. Through the common git folder
    # as a hooks folder may serve other repositories, where the copy is missing.
    HOOK_LINE = "rxmap_hook=\"$(git rev-parse --git-common-dir)/rxmap-post-commit\"; " \
                "if [ -f \"$rxmap_hook\" ]; then sh \"$rxmap_hook\"; fi\n".freeze
    SHELL_SHEBANG = %r{\A#!\s*\S*/(?:env\s+)?(?:sh|bash|dash)(?:\s.*)?$}
    # In the worktree's git folder, the hash of the hook last warned about as not a shell script
    HOOK_WARNED = "rxmap-hook-warned".freeze

    SECTION_HEADER = /\A\s*\[filter\s+"rxmap"\]/
    ANY_HEADER = /\A\s*\[[^\]]*\]/

    # The converter's own RxMap::MARSHAL_HEADER, here so that a launch with no text maps needn't
    # load the converter
    MARSHAL_HEADER = "\x04\x08".b.freeze
    # The tracked data files, which the filter stores as text: every .rxdata in Data that git tracks
    # and the game doesn't build from other sources: maps, CommonEvents, MapInfos, Tilesets, System,
    # PkmnAnimations and Animations. The post-commit hook's loop, Zip-Release.ps1's Get-TextMaps and
    # rxmap_roundtrip.rb's glob list the same files.
    FILTERED_NAME = /\A(?:Map\d+|CommonEvents|MapInfos|Tilesets|System|PkmnAnimations|Animations)\.rxdata\z/i

    # The debug game's magic_number, which a save records and Game.load_map compares to reload a
    # map whose data changed. It follows every tracked data file's size and modified time: System's
    # text leaves magic_number out, so a pull that changes only maps wouldn't change it otherwise.
    def data_stamp(root)
        data = File.join(root, "Data")
        listing = Dir.children(data).grep(FILTERED_NAME).sort.map do |name|
            stat = File.stat(File.join(data, name))
            "#{name} #{stat.size} #{stat.mtime.to_i} #{stat.mtime.nsec}"
        end
        # Kept to 30 bits, so that Marshal writes a plain integer
        return Zlib.crc32(listing.join("\n")) & 0x3FFFFFFF
    end

    # The LAUNCHER_FILES key for the platform System.platform names, or nil where there's no
    # launcher. None in Wine, which reports Windows, though git there runs natively and can't run
    # the Windows launcher; a contributor there sets the filter up by hand.
    def launcher_platform(name, wine)
        return if wine
        return :windows if name[/Windows/]
        return :linux if name[/Linux/]
    end

    # Copies the filter, with platform's launcher, into the git folder of the checkout at root,
    # points git's config at it, and has the post-commit hook run the copied hook.
    # Run from the working tree, the files would be missing mid-checkout, and another branch's
    # checkout would replace the code the filter runs. Does nothing outside a checkout, or where
    # the files are missing, as in a release. Leaves the config alone when a copy failed, as git
    # would fail on every tracked data file with the required filter pointing at a missing launcher.
    def install(root, platform)
        git_dir = config_dir(root)
        return if git_dir.nil? || !File.file?(File.join(git_dir, "config"))

        files = LAUNCHER_FILES.fetch(platform).merge(SHARED_FILES)
        sources = files.transform_values { |source| File.join(root, source) }
        return unless sources.values.all? { |source| File.file?(source) }

        copied = sources.map { |name, source| copy_if_changed(source, File.join(git_dir, name)) }
        return unless copied.all?

        launcher = File.join(git_dir, files.keys.first)
        make_executable(launcher)
        config = File.join(git_dir, "config")
        write_config(config, section(launcher))
        set_renormalize(root) if filter_installed?(config)
        install_hook(root)
    end

    # Has git run both sides of a merge through the filter, so merging a branch from before it, whose
    # data files are binary, merges them as text. Only where no config sets it, keeping a user's own
    # choice and writing nothing on a normal launch. Through git, as a merge needs it anyway; and so
    # never touching the user's own [merge] section.
    def set_renormalize(root)
        git = find_git
        return if git.nil?
        return unless run_git(git, root, "config", "--get", "--default", "", "merge.renormalize").chomp.empty?

        run_git(git, root, "config", "merge.renormalize", "true")
    rescue StandardError => e
        echoln("Couldn't set git to merge data files as text: #{e.message}")
    end

    # Git can't run a launcher that isn't executable, though Windows has no such bit
    def make_executable(path)
        File.chmod(0o755, path) if File.file?(path)
    rescue SystemCallError => e
        echoln("Couldn't make the map filter's #{File.basename(path)} executable: #{e.message}")
    end

    # Adds HOOK_LINE to the post-commit hook, writing it if missing or empty, and keeps any hook already
    # there, such as Git LFS's. Right after the shebang, so a hook that exits early still runs it.
    # Git finds the hooks folder, as core.hooksPath may be set in any of its configs.
    def install_hook(root)
        git = find_git
        if git.nil?
            echoln("Couldn't install the map filter's hook, as git wasn't found")
            return
        end

        hooks = File.expand_path(run_git(git, root, "rev-parse", "--git-path", "hooks").chomp, root)
        path = File.join(hooks, "post-commit")
        if !File.file?(path) || File.empty?(path)
            make_folder(hooks)
            write_whole(path, "#!/bin/sh\n#{HOOK_LINE}")
            # Git skips a hook that isn't executable, though not on Windows
            File.chmod(0o755, path)
            return
        end

        bytes = File.binread(path)
        lines = bytes.lines
        return if lines.include?(HOOK_LINE)

        # Another language's hook can't run a shell line
        unless lines[0]&.match?(SHELL_SHEBANG)
            marker = File.expand_path(run_git(git, root, "rev-parse", "--git-path", HOOK_WARNED).chomp, root)
            warn_once(marker, bytes, "Couldn't add the map filter's line to #{path}, as it isn't a shell script: #{HOOK_LINE}")
            return
        end

        # An older version of the line
        lines.reject! { |line| line.start_with?("rxmap_hook=") }
        lines[0] += "\n" unless lines[0].end_with?("\n")
        lines.insert(1, HOOK_LINE)
        mode = File.stat(path).mode
        write_whole(path, lines.join)
        File.chmod(mode, path)
    rescue StandardError => e
        echoln("Couldn't install the map filter's hook: #{e.message}")
    end

    # Echoes message unless marker holds the hash of the hook it was last given for, so an edited
    # hook warns again. Failing to record it only means warning again next boot.
    def warn_once(marker, hook, message)
        hash = Zlib.crc32(hook).to_s
        return if File.file?(marker) && File.binread(marker) == hash

        echoln(message)
        begin
            write_whole(marker, hash)
        rescue SystemCallError
            nil
        end
    end

    # The folder holding the checkout's config. .git is a file in a linked worktree or submodule,
    # naming its git folder, and a linked worktree's config is in the folder its commondir names.
    def config_dir(root)
        dot_git = File.join(root, ".git")
        return dot_git if File.directory?(dot_git)
        return unless File.file?(dot_git)

        target = File.read(dot_git)[/\Agitdir:\s*(.+?)\s*$/, 1]
        return if target.nil?

        git_dir = File.expand_path(target, root)
        common = File.join(git_dir, "commondir")
        return git_dir unless File.file?(common)

        return File.expand_path(File.read(common).strip, git_dir)
    end

    # Whether destination now matches source. Windows refuses to replace a running launcher; the
    # next launch tries again.
    def copy_if_changed(source, destination)
        bytes = File.binread(source)
        return true if File.file?(destination) && File.binread(destination) == bytes

        write_whole(destination, bytes)
        return true
    rescue SystemCallError => e
        echoln("Couldn't update the map filter's #{File.basename(destination)}: #{e.message}")
        return false
    end

    # With any missing parents, as core.hooksPath may name one. The game's Ruby has no FileUtils.
    def make_folder(path)
        return if File.directory?(path)
        make_folder(File.dirname(path))
        Dir.mkdir(path)
    end

    # Through a renamed temporary file, so nothing reading it meanwhile, such as a filter starting,
    # sees half a file
    def write_whole(path, bytes)
        temporary = "#{path}.tmp"
        File.binwrite(temporary, bytes)
        File.rename(temporary, path)
    rescue SystemCallError
        delete_if_present(temporary)
        raise
    end

    # Converts each tracked data file in root's Data folder that git left as text back into what RMXP
    # reads.
    # A map stays text after a conflict is resolved, as git sees no difference to smudge, and on a
    # checkout made before the filter was installed. Returns the file names of the maps converted,
    # and of those left as text, with why.
    def convert_text_maps(root)
        data = File.join(root, "Data")
        return [], {} unless File.directory?(data)

        converter = File.join(root, CONVERTER)
        converted = []
        unconverted = {}
        Dir.children(data).grep(FILTERED_NAME).sort.each do |name|
            path = File.join(data, name)
            next if File.open(path, "rb") { |file| file.read(MARSHAL_HEADER.size) } == MARSHAL_HEADER

            reason = convert(path, converter)
            reason ? unconverted[name] = reason : converted.push(name)
        end
        return converted, unconverted
    end

    # Why the text map at path stays text, or nil once it's converted. In the game's own Ruby, as
    # the converter defines its stand-ins for RMXP's classes only where the game hasn't. A
    # conflicted map stays text, since converting it would keep only what parses. A converter that
    # doesn't load, such as one left conflicted, raises a ScriptError.
    def convert(path, converter)
        return "the converter #{CONVERTER} is missing" unless File.file?(converter)

        load(converter) unless defined?(::RxMap)
        text = File.binread(path)
        return "it has git's conflict markers" if text.match?(::RxMap::CONFLICT_MARKER)

        write_whole(path, ::RxMap.to_map(text))
        return nil
    rescue StandardError, ScriptError => e
        return e.message
    end

    UNCONVERTED = ["Map left as text",
                   "These maps are still text, which RMXP shows as blank. Editing one there and saving " \
                   "would empty it. Fix each in a text editor, then launch the game again."].freeze
    UNMERGED = ["Data file left conflicted",
                "A merge couldn't combine both sides' changes to these data files. In GitHub Desktop, " \
                "choose which side's version to keep for each, then redo the other side's changes in RMXP."].freeze

    # In a message box too, since a mapper may not watch the console: RMXP shows a text map as
    # blank, and saving it after an edit there replaces it with an empty map.
    def report(problems, kind = UNCONVERTED)
        return if problems.empty?

        log, message = kind
        lines = problems.map { |name, reason| "#{name}: #{reason}" }
        lines.each { |line| echoln("#{log}, #{line}") }
        print("#{message}\n\n#{lines.join("\n")}")
    end

    # Stages each converted map, by file name, whose text equals the index's, as git would
    # otherwise list it as modified, with an empty diff: it sees the size change and skips the
    # filter. Never one with other changes or unmerged, so it never stages real work, and only where
    # the filter is installed, as git add would otherwise store the map as binary. Returns the file
    # names staged.
    def stage_unchanged(root, converted)
        return [] if converted.empty?

        git_dir = config_dir(root)
        return [] if git_dir.nil? || !filter_installed?(File.join(git_dir, "config"))

        git = find_git
        if git.nil?
            echoln("Couldn't stage the converted maps, as git wasn't found")
            return []
        end

        blobs = index_blobs(git, root, converted.map { |name| "Data/#{name}" })
        unchanged = blobs.select { |path, blob| same_text?(File.join(root, path), blob) }.keys
        run_git(git, root, "add", paths: unchanged) unless unchanged.empty?
        return unchanged.map { |path| File.basename(path) }
    end

    # Stages, through the filter, each data file .gitattributes filters but git still stores as
    # binary, as a branch from before the filter keeps them when merged: git status doesn't list them,
    # since their cached stat is unchanged, so no commit would store them as text. Only where the
    # file equals the index's copy, so it never stages real work. Returns the file names staged.
    def renormalize_binary(root)
        git_dir = config_dir(root)
        return [] if git_dir.nil? || !filter_installed?(File.join(git_dir, "config"))

        # Without git, nothing could have merged them
        git = find_git
        return [] if git.nil?

        # --eol marks binary content -text, sparing a read of every blob on every launch
        listing = run_git(git, root, "ls-files", "--eol", "-z", "--", ":(attr:filter=rxmap)", literal: false)
        binary = listing.split("\0").filter_map do |entry|
            info, path = entry.split("\t", 2)
            path if info.start_with?("i/-text ")
        end
        return [] if binary.empty?

        blobs = index_blobs(git, root, binary)
        stale = blobs.select do |path, blob|
            file = File.join(root, path)
            blob.start_with?(MARSHAL_HEADER) && File.file?(file) && File.binread(file) == blob
        end.keys
        run_git(git, root, "add", "--renormalize", paths: stale) unless stale.empty?
        return stale.map { |path| File.basename(path) }
    end

    # Merges as text each conflicted data file git merged as binary, and stages it. A branch from
    # before the filter conflicts with one after it on every data file both changed, even where one
    # side only changed its format, and web merges can't settle a binary conflict. Only where the
    # file is still this side's version, as git leaves it: one git merged as text has markers for
    # the mapper, and any other file is a resolution in progress. Returns the file names merged, and
    # of those left conflicted, with why.
    def merge_conflicts(root)
        git_dir = config_dir(root)
        return [], {} if git_dir.nil? || !filter_installed?(File.join(git_dir, "config"))

        git = find_git
        return [], {} if git.nil?

        stages = Hash.new { |hash, path| hash[path] = {} }
        listing = run_git(git, root, "ls-files", "--unmerged", "-z", "--", ":(attr:filter=rxmap)", literal: false)
        listing.split("\0").each do |entry|
            info, path = entry.split("\t", 2)
            _mode, id, stage = info.split
            stages[path][stage] = id
        end

        merged = []
        unmerged = {}
        stages.each do |path, ids|
            # A side that deleted it is a choice for the mapper
            next unless ids.keys.sort == %w[1 2 3]

            reason = merge_conflict(git, root, git_dir, path, ids)
            next if reason == :untouched

            reason ? unmerged[File.basename(path)] = reason : merged.push(path)
        end
        run_git(git, root, "add", paths: merged) unless merged.empty?
        return merged.map { |path| File.basename(path) }, unmerged
    end

    # Why path's stages, each binary or text, don't merge, nil once the file holds the merge, as
    # the map RMXP reads, or :untouched where the file isn't this side's version. That version is
    # as smudged, so binary even where git stores text. git merge-file reads files, written in the
    # git folder, as the game's Ruby may lack tmpdir. A merge that isn't a valid map fails in the
    # converter.
    def merge_conflict(git, root, git_dir, path, ids)
        converter = File.join(root, CONVERTER)
        return "the converter #{CONVERTER} is missing" unless File.file?(converter)

        load(converter) unless defined?(::RxMap)
        base, ours, theirs = read_blobs(git, root, ids.values_at("1", "2", "3"))
        file = File.join(root, path)
        smudged = ours.start_with?(MARSHAL_HEADER) ? ours : ::RxMap.to_map(ours)
        return :untouched unless File.file?(file) && File.binread(file) == smudged

        names = %w[ours base theirs].map { |name| File.join(git_dir, "rxmap-merge-#{name}") }
        names.zip([ours, base, theirs]) do |name, data|
            File.binwrite(name, data.start_with?(MARSHAL_HEADER) ? ::RxMap.to_text(data) : data)
        end
        text = IO.popen([git, "merge-file", "--stdout", *names], "rb", &:read)
        # A count of conflicts, or 255 for an error
        return "git merge-file failed" if $?.exitstatus.nil? || $?.exitstatus > 127
        return "both sides changed the same part" unless $?.success?

        write_whole(file, ::RxMap.to_map(text))
        return nil
    rescue StandardError, ScriptError => e
        return e.message
    ensure
        names&.each { |name| delete_if_present(name) }
    end

    # As bytes, as the blob is. A map the converter can't read back is left for git to show.
    def same_text?(path, blob)
        return ::RxMap.to_text(File.binread(path)).b == blob
    rescue StandardError => e
        echoln("Couldn't compare #{File.basename(path)} with git's copy: #{e.message}")
        return false
    end

    def filter_installed?(config)
        return File.file?(config) && File.binread(config).lines.any? { |line| line.match?(SECTION_HEADER) }
    end

    # git on PATH, else GitHub Desktop's own, which may be the only one and is never on PATH. Its
    # cmd/git.exe sets up the PATH git needs to find its sh, which runs the filter. A game in Wine
    # finds neither.
    def find_git
        ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).each do |folder|
            ["git.exe", "git"].each do |name|
                path = File.join(folder.delete('"'), name)
                return path if File.file?(path) && File.executable?(path)
            end
        end

        local = ENV.fetch("LOCALAPPDATA", nil)
        return if local.nil?

        # One app-<version> folder for each version installed and not yet cleaned up
        desktop = Dir.glob(File.join(local.tr("\\", "/"), "GitHubDesktop", "app-*", "resources", "app", "git", "cmd", "git.exe"))
        return desktop.max_by { |path| path[%r{/app-([\d.]+)/}, 1].to_s.split(".").map(&:to_i) }
    end

    # Each path's blob in the index, leaving out those untracked or unmerged
    def index_blobs(git, root, paths)
        wanted = paths.to_h { |path| [path, true] }
        stages = Hash.new { |hash, path| hash[path] = [] }
        # The whole folder, as ls-files can't read paths from stdin
        run_git(git, root, "ls-files", "--stage", "-z", "--", "Data").split("\0").each do |entry|
            info, path = entry.split("\t", 2)
            next unless wanted[path]

            _mode, id, stage = info.split
            stages[path].push([id, stage])
        end
        ids = stages.filter_map { |path, entries| [path, entries[0][0]] if entries.map(&:last) == ["0"] }.to_h
        return ids.keys.zip(read_blobs(git, root, ids.values)).to_h
    end

    # Through one git for every blob, since a fresh clone can have every map to stage. One at a
    # time, as git flushes each, so neither side's pipe fills while the other waits.
    def read_blobs(git, root, ids)
        return [] if ids.empty?

        blobs = IO.popen([git, "-C", root, "cat-file", "--batch"], "r+b") do |pipe|
            ids.map do |id|
                pipe.write("#{id}\n")
                pipe.flush
                header = pipe.gets
                size = header && header[/\A\h+ blob (\d+)\n\z/, 1]
                raise "git couldn't read blob #{id}" if size.nil?

                blob = pipe.read(size.to_i)
                raise "git stopped partway through blob #{id}" unless blob&.bytesize == size.to_i && pipe.read(1) == "\n"

                blob
            end
        end
        raise "git cat-file failed" unless $?.success?

        return blobs
    end

    # Its error goes to the console, as git writes it. Any paths go through stdin, as every map
    # could pass Windows' limit on a command line's length, and git reads them all before it
    # writes. --literal-pathspecs keeps them from being read as patterns, unless literal is false.
    def run_git(git, root, *arguments, paths: nil, literal: true)
        command = [git, "-C", root, *("--literal-pathspecs" if literal), *arguments]
        command += ["--pathspec-from-file=-", "--pathspec-file-nul"] if paths
        output = IO.popen(command, "r+b") do |pipe|
            pipe.write(paths.map { |path| "#{path}\0" }.join) if paths
            pipe.close_write
            pipe.read
        end
        raise "git #{arguments[0]} failed" unless $?.success?

        return output
    end

    # git's config for the filter. required, or a failed conversion would store the map as binary.
    # The command goes through git's sh, and the value is quoted so # and ; in the path aren't read
    # as comments.
    def section(launcher)
        command = "#{shell_quote(launcher)} process"
        return "[filter \"rxmap\"]\n\tprocess = #{config_quote(command)}\n\trequired = true\n"
    end

    def shell_quote(text)
        return "'#{text.gsub("'") { "'\\''" }}'"
    end

    def config_quote(text)
        return "\"#{text.gsub(/[\\"]/) { |c| "\\#{c}" }}\""
    end

    # Replaces any rxmap sections with wanted, at the end. Written as text, as git may be off PATH,
    # taking git's own lock so it never overwrites a change git is making; if git holds it, the next
    # launch tries again.
    def write_config(path, wanted)
        # As bytes, keeping the file's own line endings and any encoding
        wanted = wanted.b
        lines = File.binread(path).lines
        kept = []
        found = []
        inside = false
        lines.each do |line|
            inside = line.match?(SECTION_HEADER) if line.match?(ANY_HEADER)
            (inside ? found : kept).push(line)
        end
        return if found.join == wanted

        kept[-1] += "\n" if kept.any? && !kept[-1].end_with?("\n")
        replace_locked(path, kept.join + wanted)
    end

    def replace_locked(path, bytes)
        lock = "#{path}.lock"
        created = false
        File.open(lock, File::WRONLY | File::CREAT | File::EXCL | File::BINARY) do |file|
            created = true
            file.write(bytes)
        end
        File.rename(lock, path)
        # The lock is gone now, and any there next is git's
        created = false
    rescue Errno::EEXIST
        echoln("Couldn't install the map filter: git has its config locked") unless created
    ensure
        # A lock left behind would stop git working. Never git's own.
        delete_if_present(lock) if created
    end

    def delete_if_present(path)
        File.delete(path)
    rescue SystemCallError
        nil
    end

    # A debug boot's steps, each reporting its own failure so the rest and the game still run.
    # Installs only for a platform with a launcher.
    def boot(root, platform)
        if platform
            begin
                install(root, platform)
            rescue StandardError => e
                echoln("Couldn't install the map filter: #{e.message}")
            end
        end

        # Any platform, as the converter runs in the game's own Ruby
        converted = []
        begin
            converted, unconverted = convert_text_maps(root)
            report(unconverted)
        rescue StandardError => e
            echoln("Couldn't convert the maps left as text: #{e.message}")
        end

        begin
            stage_unchanged(root, converted)
        rescue StandardError => e
            echoln("Couldn't stage the converted maps: #{e.message}")
        end

        begin
            _merged, unmerged = merge_conflicts(root)
            report(unmerged, UNMERGED)
        rescue StandardError => e
            echoln("Couldn't merge the conflicted data files: #{e.message}")
        end

        begin
            renormalize_binary(root)
        rescue StandardError => e
            echoln("Couldn't store the data files git still has as binary as text: #{e.message}")
        end
    end
end

if $DEBUG
    # is_wine? is mkxp-z's, missing from some builds
    wine = System.respond_to?(:is_wine?) && System.is_wine?
    MapFilter.boot(Dir.pwd, MapFilter.launcher_platform(System.platform, wine))
end
