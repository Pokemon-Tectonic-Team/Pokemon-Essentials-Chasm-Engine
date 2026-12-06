# Installs git's filter that stores maps as text (Tools/rxmap/rxmap.rb), on every debug launch, so
# that a fresh clone gets it and a changed converter replaces the old copy. Git shares no config,
# since a filter runs arbitrary code, so each checkout installs its own. Also converts the maps git
# left as text, and reports those it can't.
module MapFilter
    module_function

    # Each file the filter runs, by its source relative to the game's folder. The launcher finds the
    # other two beside itself.
    FILES = {
        "rxmap.exe"              => "Tools/rxmap/rxmap.exe",
        "rxmap.rb"               => "Tools/rxmap/rxmap.rb",
        "x64-msvcrt-ruby310.dll" => "x64-msvcrt-ruby310.dll",
    }.freeze

    SECTION_HEADER = /\A\s*\[filter\s+"rxmap"\]/
    ANY_HEADER = /\A\s*\[[^\]]*\]/

    # The converter's own RxMap::MARSHAL_HEADER, here so that a launch with no text maps needn't
    # load the converter
    MARSHAL_HEADER = "\x04\x08".b.freeze
    MAP_NAME = /\AMap\d+\.rxdata\z/i

    # Copies the filter into the git folder of the checkout at root and points git's config at it.
    # Run from the working tree, the files would be missing mid-checkout, and another branch's
    # checkout would replace the code the filter runs. Does nothing outside a checkout, or where
    # the files are missing, as in a release.
    def install(root)
        git_dir = config_dir(root)
        return if git_dir.nil? || !File.file?(File.join(git_dir, "config"))

        sources = FILES.transform_values { |source| File.join(root, source) }
        return unless sources.values.all? { |source| File.file?(source) }

        sources.each { |name, source| copy_if_changed(source, File.join(git_dir, name)) }
        write_config(File.join(git_dir, "config"), section(File.join(git_dir, "rxmap.exe")))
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

    # Windows refuses to replace a running launcher; the next launch tries again.
    def copy_if_changed(source, destination)
        bytes = File.binread(source)
        return if File.file?(destination) && File.binread(destination) == bytes

        write_whole(destination, bytes)
    rescue SystemCallError => e
        echoln("Couldn't update the map filter's #{File.basename(destination)}: #{e.message}")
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

    # Converts each map in root's Data folder that git left as text back into the map RMXP reads.
    # A map stays text after a conflict is resolved, as git sees no difference to smudge. Returns
    # each map left as text, by file name, with why.
    def convert_text_maps(root)
        data = File.join(root, "Data")
        return {} unless File.directory?(data)

        converter = File.join(root, FILES["rxmap.rb"])
        unconverted = {}
        Dir.children(data).grep(MAP_NAME).sort.each do |name|
            reason = convert(File.join(data, name), converter)
            unconverted[name] = reason if reason
        end
        return unconverted
    end

    # Why the map at path stays text, or nil if it's binary or now converted. In the game's own
    # Ruby, as the converter defines its stand-ins for RMXP's classes only where the game hasn't. A
    # conflicted map stays text, since converting it would keep only what parses. A converter that
    # doesn't load, such as one left conflicted, raises a ScriptError.
    def convert(path, converter)
        return if File.open(path, "rb") { |file| file.read(MARSHAL_HEADER.size) } == MARSHAL_HEADER
        return "the converter #{FILES['rxmap.rb']} is missing" unless File.file?(converter)

        load(converter) unless defined?(::RxMap)
        text = File.binread(path)
        return "it has git's conflict markers" if text.match?(::RxMap::CONFLICT_MARKER)

        write_whole(path, ::RxMap.to_map(text))
        return nil
    rescue StandardError, ScriptError => e
        return e.message
    end

    # In a message box too, since a mapper may not watch the console: RMXP shows a text map as
    # blank, and saving it after an edit there replaces it with an empty map.
    def report(unconverted)
        return if unconverted.empty?

        lines = unconverted.map { |name, reason| "#{name}: #{reason}" }
        lines.each { |line| echoln("Map left as text, #{line}") }
        print("These maps are still text, which RMXP shows as blank. Editing one there and saving " \
              "would empty it. Fix each in a text editor, then launch the game again.\n\n#{lines.join("\n")}")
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
end

if $DEBUG
    # Windows only, as the launcher is. A game in Wine reports Windows too, though git there runs
    # natively and can't run the launcher.
    if System.platform[/Windows/]
        begin
            MapFilter.install(Dir.pwd)
        rescue StandardError => e
            echoln("Couldn't install the map filter: #{e.message}")
        end
    end

    # Any platform, as the converter runs in the game's own Ruby
    begin
        MapFilter.report(MapFilter.convert_text_maps(Dir.pwd))
    rescue StandardError => e
        echoln("Couldn't convert the maps left as text: #{e.message}")
    end
end
