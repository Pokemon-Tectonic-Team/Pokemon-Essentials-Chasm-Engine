require_relative "../support/test_helper"
require "fileutils"
require "tmpdir"

# Git never runs: answer_git answers for it, from what each test sets.
class MapFilterTest < Minitest::Test
    FIND_GIT = MapFilter.method(:find_git)
    MAP_PATH = "Data/Map001.rxdata".freeze

    def run(...)
        MapFilter.stub(:find_git, -> { @git }) do
            MapFilter.stub(:run_git, method(:answer_git)) do
                MapFilter.stub(:read_blobs, ->(_git, _root, ids) { @blobs.values_at(*ids) }) { super }
            end
        end
    end

    CORE = "[core]\n\tbare = false\n".freeze

    def setup
        @root = Dir.mktmpdir("map filter")
        write("Tools/rxmap/rxmap.exe", "launcher")
        write("Tools/rxmap/rxmap.rb", "converter")
        write("x64-msvcrt-ruby310.dll", "ruby")
        write("Tools/rxmap/rxmap", "linux launcher")
        write("lib64/libruby.so.3.1", "linux ruby")
        write("lib64/libcrypt.so.1", "libcrypt")
        write("Tools/rxmap/post-commit", "hook")
        write(".git/config", CORE)
        # Each path's content at each of its index stages, by blob ID
        @index = {}
        @blobs = {}
        # Each git add's options and paths
        @added = []
        @git = "git"
        @git_fails = false
        @git_folder = ".git"
        @hooks = nil
        @renormalize = ""
    end

    # What git prints for the commands MapFilter runs
    def answer_git(_git, _root, *arguments, paths: [], **)
        raise "git failed" if @git_fails

        case arguments
        in ["ls-files", "--eol", *] then index_entries { |_stage, id| "i/#{@blobs[id].start_with?(MapFilter::MARSHAL_HEADER) ? '-text' : 'lf'} w/-text attr/-text" }
        in ["ls-files", "--unmerged", *] then index_entries { |stage, id| "100644 #{id} #{stage}" unless stage == "0" }
        in ["ls-files", "--stage", *] then index_entries { |stage, id| "100644 #{id} #{stage}" }
        in ["rev-parse", "--git-path", "hooks"] then "#{@hooks || "#{@git_folder}/hooks"}\n"
        in ["rev-parse", "--git-path", name] then "#{@git_folder}/#{name}\n"
        in ["config", "--get", *] then "#{@renormalize}\n"
        in ["config", "merge.renormalize", value] then @renormalize = value
        in ["add", *options] then @added.push([*options, *paths])
        end
    end

    # The NUL-ended entries of git ls-files, from each entry's details
    def index_entries
        return @index.flat_map { |path, stages| stages.filter_map { |stage, id| yield(stage, id)&.then { |info| "#{info}\t#{path}\0" } } }.join
    end

    # Puts path in the index, with contents as its stages: one, or a conflict's base, ours and theirs
    def index(path, *contents)
        first = contents.size == 1 ? 0 : 1
        @index[path] = contents.each_with_index.to_h do |content, position|
            id = "#{File.basename(path)}-#{position}"
            @blobs[id] = content.b
            [(first + position).to_s, id]
        end
    end

    def teardown
        FileUtils.remove_entry(@root)
    end

    def write(relative, text)
        path = File.join(@root, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.binwrite(path, text)
    end

    def read(relative)
        return File.binread(File.join(@root, relative))
    end

    # The config's section for the filter, with the launcher's path as quoted in it
    def filter_section(launcher)
        return "[filter \"rxmap\"]\n\tprocess = \"'#{launcher}' process\"\n\trequired = true\n"
    end

    def test_install_copies_the_filter_into_the_git_folder
        MapFilter.install(@root, :windows)

        copies = ["rxmap.exe", "rxmap.rb", "x64-msvcrt-ruby310.dll", "rxmap-post-commit"].map { |name| read(".git/#{name}") }

        assert_equal ["launcher", "converter", "ruby", "hook"], copies
    end

    def test_install_on_linux_copies_its_launcher_and_libraries
        MapFilter.install(@root, :linux)

        copies = ["rxmap", "libruby.so.3.1", "libcrypt.so.1", "rxmap.rb", "rxmap-post-commit"].map { |name| read(".git/#{name}") }

        assert_equal ["linux launcher", "linux ruby", "libcrypt", "converter", "hook"], copies
        refute_path_exists File.join(@root, ".git", "rxmap.exe")
    end

    def test_install_on_linux_points_git_at_the_copied_launcher
        MapFilter.install(@root, :linux)

        assert_equal CORE + filter_section("#{@root}/.git/rxmap"), read(".git/config")
    end

    def test_install_on_linux_makes_the_launcher_executable
        skip("Windows has no executable bit") if Gem.win_platform?
        File.chmod(0o644, File.join(@root, "Tools/rxmap/rxmap"))
        MapFilter.install(@root, :linux)

        assert File.executable?(File.join(@root, ".git", "rxmap"))
    end

    def test_install_on_linux_does_nothing_without_a_library
        File.delete(File.join(@root, "lib64", "libcrypt.so.1"))
        MapFilter.install(@root, :linux)

        assert_equal CORE, read(".git/config")
        refute_path_exists File.join(@root, ".git", "rxmap")
    end

    def test_install_reports_a_launcher_it_cannot_make_executable
        lines = File.stub(:chmod, ->(*) { raise Errno::EPERM }) { echoed { MapFilter.install(@root, :linux) } }

        assert_includes lines, "Couldn't make the map filter's rxmap executable: Operation not permitted"
    end

    def test_launcher_platform_reads_system_platform
        platforms = ["Windows", "Linux", "macOS", "Android"].map { |name| MapFilter.launcher_platform(name, false) }

        assert_equal [:windows, :linux, nil, nil], platforms
    end

    def test_launcher_platform_is_none_in_wine
        assert_nil MapFilter.launcher_platform("Windows", true)
    end

    def test_install_points_git_at_the_copied_launcher
        MapFilter.install(@root, :windows)

        assert_equal CORE + filter_section("#{@root}/.git/rxmap.exe"), read(".git/config")
    end

    def test_install_quotes_a_path_for_both_git_and_its_shell
        FileUtils.mv(@root, "#{@root} it's #1; ok")
        @root = "#{@root} it's #1; ok"
        MapFilter.install(@root, :windows)

        # The quote ended, escaped and reopened for the shell, with the backslash doubled for git
        quoted = @root.sub("'") { "'\\\\''" }

        assert_equal CORE + filter_section("#{quoted}/.git/rxmap.exe"), read(".git/config")
    end

    def test_install_replaces_an_old_filter_section_and_keeps_the_rest
        write(".git/config", "#{CORE}[filter \"rxmap\"]\n\tclean = old\n[user]\n\tname = someone")
        MapFilter.install(@root, :windows)

        expected = "#{CORE}[user]\n\tname = someone\n#{MapFilter.section(File.join(@root, '.git', 'rxmap.exe'))}"

        assert_equal expected, read(".git/config")
    end

    def test_install_has_git_merge_data_files_as_text
        MapFilter.install(@root, :windows)

        assert_equal "true", @renormalize
    end

    def test_install_keeps_a_users_own_renormalize
        @renormalize = "false"
        MapFilter.install(@root, :windows)

        assert_equal "false", @renormalize
    end

    def test_install_sets_renormalize_only_with_the_filter_config_written
        write(".git/config.lock", "git's")
        MapFilter.install(@root, :windows)

        assert_empty @renormalize
    end

    def test_install_sets_the_filter_without_git_but_not_renormalize
        @git = nil
        lines = echoed { MapFilter.install(@root, :windows) }

        assert_equal CORE + filter_section("#{@root}/.git/rxmap.exe"), read(".git/config")
        assert_empty @renormalize
        assert_equal ["Couldn't install the map filter's hook, as git wasn't found"], lines
    end

    def test_install_reports_git_failing
        @git_fails = true
        lines = echoed { MapFilter.install(@root, :windows) }

        assert_equal ["Couldn't set git to merge data files as text: git failed",
                      "Couldn't install the map filter's hook: git failed"], lines
    end

    def test_install_leaves_an_installed_filter_untouched
        MapFilter.install(@root, :windows)
        config = File.join(@root, ".git", "config")
        File.utime(Time.at(0), Time.at(0), config)
        MapFilter.install(@root, :windows)

        assert_equal Time.at(0), File.mtime(config)
    end

    def test_install_replaces_a_copy_when_its_source_changes
        MapFilter.install(@root, :windows)
        write("Tools/rxmap/rxmap.rb", "newer converter")
        MapFilter.install(@root, :windows)

        assert_equal "newer converter", read(".git/rxmap.rb")
    end

    def test_install_finds_a_linked_worktrees_common_git_folder
        write("main/.git/config", CORE)
        write("main/.git/worktrees/side/commondir", "../..\n")
        FileUtils.remove_entry(File.join(@root, ".git"))
        write(".git", "gitdir: main/.git/worktrees/side\n")
        @git_folder = "main/.git"
        MapFilter.install(@root, :windows)

        assert_equal CORE + filter_section("#{@root}/main/.git/rxmap.exe"), read("main/.git/config")
        assert_equal "converter", read("main/.git/rxmap.rb")
    end

    def test_install_uses_a_submodules_own_git_folder
        write("parent/.git/modules/game/config", CORE)
        FileUtils.remove_entry(File.join(@root, ".git"))
        write(".git", "gitdir: parent/.git/modules/game\n")
        @git_folder = "parent/.git/modules/game"
        MapFilter.install(@root, :windows)

        assert_equal CORE + filter_section("#{@root}/parent/.git/modules/game/rxmap.exe"), read("parent/.git/modules/game/config")
    end

    def test_install_keeps_a_configs_crlf_lines
        write(".git/config", "[core]\r\n\tbare = false\r\n")
        MapFilter.install(@root, :windows)

        assert read(".git/config").start_with?("[core]\r\n\tbare = false\r\n[filter")
    end

    def test_install_does_nothing_without_the_converter
        File.delete(File.join(@root, "Tools", "rxmap", "rxmap.rb"))
        MapFilter.install(@root, :windows)

        assert_equal CORE, read(".git/config")
        refute_path_exists File.join(@root, ".git", "rxmap.exe")
    end

    def test_install_leaves_the_config_when_a_copy_fails
        # A folder in the launcher's place can't be replaced
        FileUtils.mkdir_p(File.join(@root, ".git", "rxmap.exe"))
        MapFilter.install(@root, :windows)

        assert_equal CORE, read(".git/config")
    end

    def test_install_leaves_a_config_git_has_locked
        write(".git/config.lock", "git's")
        MapFilter.install(@root, :windows)

        assert_equal CORE, read(".git/config")
        assert_equal "git's", read(".git/config.lock")
    end

    # A map of 2 by 1 tiles with no events. It has no Tone or Color, so the converter's stand-ins
    # and the harness's classes are enough to load the converter in this process.
    MAP_TEXT = <<~TEXT.freeze
        rxmap 1
        tileset_id 1
        autoplay_bgm false
        bgm Audio("", 100, 100)
        autoplay_bgs false
        bgs Audio("", 80, 100)
        encounter_step 30

        Layer 0
          1 2

        Layer 1
          0 0

        Layer 2
          0 0
    TEXT

    TILESET_2 = MAP_TEXT.sub("tileset_id 1\n", "tileset_id 2\n").freeze

    SYSTEM_TEXT = File.read(File.expand_path("../Tools/rxmap_system.txt", __dir__), encoding: "UTF-8").gsub("\r\n", "\n").freeze
    # No timings, whose flash color the harness's Color can't load
    ANIMATIONS_TEXT = "rxanims 1\n\nAnimation \"Intro\"\n  graphic \"\" hue 0 position 4 scope 0\n  Frame\n".freeze
    MAP_ANIMATIONS_TEXT = "rxmapanims 1\n\nAnimation 1 \"\"\n  animation_name \"\" animation_hue 0 position 1\n  Frame\n    " \
                          "0: -1 8 -16 100 0 0 255 0\n".freeze

    def with_real_converter
        write("Tools/rxmap/rxmap.rb", File.binread(File.expand_path("../../Tools/rxmap/rxmap.rb", __dir__)))
    end

    def test_convert_text_maps_turns_a_text_map_back_into_the_map_rmxp_reads
        with_real_converter
        write("Data/Map001.rxdata", MAP_TEXT)

        assert_equal [["Map001.rxdata"], {}], MapFilter.convert_text_maps(@root)
        assert_equal MAP_TEXT, RxMap.to_text(read("Data/Map001.rxdata"))
    end

    # The data stamp before and after a change, given as a block
    def stamps_around
        write("Data/Map001.rxdata", "map")
        write("Data/Troops.rxdata", "troops")
        File.utime(Time.at(1000), Time.at(1000), File.join(@root, "Data/Map001.rxdata"))
        before = MapFilter.data_stamp(@root)
        yield
        return before, MapFilter.data_stamp(@root)
    end

    def test_data_stamp_changes_with_a_tracked_data_files_time
        before, after = stamps_around { File.utime(Time.at(2000), Time.at(2000), File.join(@root, "Data/Map001.rxdata")) }

        refute_equal before, after
        assert_operator after, :<, 2**30
    end

    def test_data_stamp_ignores_other_data_files
        before, after = stamps_around { write("Data/Troops.rxdata", "troops changed") }

        assert_equal before, after
    end

    def test_convert_text_maps_converts_every_tracked_data_file
        with_real_converter
        write("Data/CommonEvents.rxdata", "rxcommon 1\n\nCommonEvent 1 \"\"\n")
        write("Data/MapInfos.rxdata", "rxinfos 1\n\nMap 1 \"Intro\" scroll 320 240\n")
        write("Data/Tilesets.rxdata", "rxtiles 1\n\nTileset 1 \"\"\n")
        write("Data/System.rxdata", SYSTEM_TEXT)
        write("Data/PkmnAnimations.rxdata", ANIMATIONS_TEXT)
        write("Data/Animations.rxdata", MAP_ANIMATIONS_TEXT)
        converted, left = MapFilter.convert_text_maps(@root)

        assert_equal [["Animations.rxdata", "CommonEvents.rxdata", "MapInfos.rxdata", "PkmnAnimations.rxdata", "System.rxdata",
                       "Tilesets.rxdata"], {}],
                     [converted.sort, left]
        assert(converted.all? { |name| read("Data/#{name}").start_with?(MapFilter::MARSHAL_HEADER) })
    end

    def test_convert_text_maps_leaves_a_conflicted_map_as_text
        with_real_converter
        conflicted = MAP_TEXT.sub("tileset_id 1\n", "<<<<<<< ours\ntileset_id 1\n=======\ntileset_id 2\n>>>>>>> theirs\n")
        write("Data/Map002.rxdata", conflicted)

        assert_equal [[], { "Map002.rxdata" => "it has git's conflict markers" }], MapFilter.convert_text_maps(@root)
        assert_equal conflicted, read("Data/Map002.rxdata")
    end

    def test_convert_text_maps_reports_text_that_is_not_a_map
        with_real_converter
        write("Data/Map003.rxdata", "not a map")

        assert_equal ["Map003.rxdata"], MapFilter.convert_text_maps(@root)[1].keys
        assert_equal "not a map", read("Data/Map003.rxdata")
    end

    def test_convert_text_maps_leaves_binary_maps_and_other_data_alone
        write("Data/Map004.rxdata", "#{MapFilter::MARSHAL_HEADER}rest")
        write("Data/Actors.rxdata", "text")

        assert_equal [[], {}], MapFilter.convert_text_maps(@root)
        assert_equal "#{MapFilter::MARSHAL_HEADER}rest".b, read("Data/Map004.rxdata")
    end

    def test_convert_text_maps_reports_a_missing_converter
        File.delete(File.join(@root, "Tools", "rxmap", "rxmap.rb"))
        write("Data/Map005.rxdata", MAP_TEXT)

        assert_equal [[], { "Map005.rxdata" => "the converter Tools/rxmap/rxmap.rb is missing" }],
                     MapFilter.convert_text_maps(@root)
    end

    # A checkout with the converter and the filter installed, whose index holds contents for
    # Data/Map001.rxdata, as one stage or a conflict's three. The working tree has map, converted.
    def with_index(*contents, map: MAP_TEXT)
        with_real_converter
        load(File.join(@root, MapFilter::CONVERTER)) unless defined?(::RxMap)
        write(".git/config", CORE + filter_section("rxmap.exe"))
        index(MAP_PATH, *contents)
        write(MAP_PATH, RxMap.to_map(map))
    end

    def test_stage_unchanged_stages_a_converted_map_whose_text_equals_the_index
        with_index(MAP_TEXT)

        assert_equal ["Map001.rxdata"], MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        assert_equal [[MAP_PATH]], @added
    end

    def test_stage_unchanged_leaves_a_map_that_was_not_converted
        with_index(MAP_TEXT)
        index("Data/Map002.rxdata", MAP_TEXT)
        MapFilter.stage_unchanged(@root, ["Map001.rxdata"])

        assert_equal [[MAP_PATH]], @added
    end

    def test_stage_unchanged_compares_text_beyond_ascii
        accented = MAP_TEXT.sub('bgm Audio(""', 'bgm Audio("Café"')
        with_index(accented, map: accented)

        assert_equal ["Map001.rxdata"], MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
    end

    def test_stage_unchanged_leaves_a_map_with_other_changes
        with_index(TILESET_2)

        assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        assert_empty @added
    end

    def test_stage_unchanged_leaves_an_unmerged_map
        with_index(MAP_TEXT, MAP_TEXT, MAP_TEXT)

        assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        assert_empty @added
    end

    def test_stage_unchanged_reports_a_missing_git
        with_index(MAP_TEXT)
        @git = nil
        lines = echoed { assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"]) }

        assert_equal ["Couldn't stage the converted maps, as git wasn't found"], lines
    end

    def test_stage_unchanged_leaves_a_map_it_cannot_read
        with_index(MAP_TEXT)
        write(MAP_PATH, "not a map")
        lines = echoed { assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"]) }

        assert_equal 1, lines.size
        assert_match(/\ACouldn't compare Map001.rxdata with git's copy: /, lines[0])
    end

    def test_stage_unchanged_needs_the_filter_installed
        with_index(MAP_TEXT)
        write(".git/config", CORE)

        assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        assert_empty @added
    end

    # with_index, where the index stores the map as binary, as a merged branch from before the filter does
    def with_binary_index(map: MAP_TEXT)
        with_index(MAP_TEXT, map: map)
        index(MAP_PATH, RxMap.to_map(MAP_TEXT))
    end

    def test_renormalize_binary_stages_an_unchanged_binary_map_through_the_filter
        with_binary_index

        assert_equal ["Map001.rxdata"], MapFilter.renormalize_binary(@root)
        assert_equal [["--renormalize", MAP_PATH]], @added
    end

    def test_renormalize_binary_leaves_a_map_stored_as_text
        with_index(MAP_TEXT)

        assert_empty MapFilter.renormalize_binary(@root)
        assert_empty @added
    end

    def test_renormalize_binary_leaves_a_map_with_other_changes
        with_binary_index(map: TILESET_2)

        assert_empty MapFilter.renormalize_binary(@root)
        assert_empty @added
    end

    def test_renormalize_binary_leaves_a_deleted_map
        with_binary_index
        File.delete(File.join(@root, MAP_PATH))

        assert_empty MapFilter.renormalize_binary(@root)
    end

    def test_renormalize_binary_needs_the_filter_installed
        with_binary_index
        write(".git/config", CORE)

        assert_empty MapFilter.renormalize_binary(@root)
        assert_empty @added
    end

    # merge_conflicts's answer for a conflicted map whose merge gives reason
    def merge_conflicts(reason)
        with_index(MAP_TEXT, TILESET_2, MAP_TEXT, map: TILESET_2)
        return MapFilter.stub(:merge_conflict, reason) { MapFilter.merge_conflicts(@root) }
    end

    def test_merge_conflicts_stages_a_merged_map
        assert_equal [["Map001.rxdata"], {}], merge_conflicts(nil)
        assert_equal [[MAP_PATH]], @added
    end

    def test_merge_conflicts_reports_a_map_it_cannot_merge
        assert_equal [[], { "Map001.rxdata" => "why" }], merge_conflicts("why")
        assert_empty @added
    end

    def test_merge_conflicts_leaves_a_map_one_side_deleted
        with_index(MAP_TEXT, TILESET_2, map: TILESET_2)
        never = ->(*) { flunk("merged it") }

        assert_equal [[], {}], MapFilter.stub(:merge_conflict, never) { MapFilter.merge_conflicts(@root) }
    end

    def test_merge_conflicts_leaves_a_resolution_in_progress
        with_index(MAP_TEXT, TILESET_2, MAP_TEXT, map: MAP_TEXT)

        assert_equal [[], {}], MapFilter.merge_conflicts(@root)
        assert_empty @added
    end

    def test_merge_conflicts_needs_the_filter_installed
        with_index(MAP_TEXT, TILESET_2, MAP_TEXT, map: TILESET_2)
        write(".git/config", CORE)

        assert_equal [[], {}], MapFilter.merge_conflicts(@root)
        assert_empty @added
    end

    def test_merge_conflicts_reports_a_missing_converter
        with_index(MAP_TEXT, TILESET_2, MAP_TEXT, map: TILESET_2)
        File.delete(File.join(@root, MapFilter::CONVERTER))

        assert_equal [[], { "Map001.rxdata" => "the converter Tools/rxmap/rxmap.rb is missing" }],
                     MapFilter.merge_conflicts(@root)
    end

    def hook(relative = ".git/hooks/post-commit")
        return read(relative)
    end

    def test_install_hook_creates_a_post_commit_hook
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook
    end

    def test_install_hook_adds_its_line_once_right_after_an_existing_hooks_shebang
        write(".git/hooks/post-commit", "#!/usr/bin/env bash\nexit 2\n")
        2.times { MapFilter.install_hook(@root) }

        assert_equal "#!/usr/bin/env bash\n#{MapFilter::HOOK_LINE}exit 2\n", hook
    end

    def test_install_hook_replaces_an_old_line
        write(".git/hooks/post-commit", "#!/bin/sh\nexit 2\nrxmap_hook=old\n")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}exit 2\n", hook
    end

    def test_install_hook_fills_an_empty_hook
        write(".git/hooks/post-commit", "")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook
    end

    def test_install_hook_uses_core_hooks_path
        @hooks = "shared hooks"
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook("shared hooks/post-commit")
    end

    def test_install_hook_makes_a_missing_hooks_paths_parents
        @hooks = "tools/git/hooks"
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook("tools/git/hooks/post-commit")
    end

    def test_install_hook_leaves_another_languages_hook
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        MapFilter.install_hook(@root)

        assert_equal "#!/usr/bin/env python\n", hook
    end

    # What MapFilter echoes while the block runs
    def echoed(&)
        lines = []
        MapFilter.stub(:echoln, ->(text) { lines.push(text) }, &)
        return lines
    end

    def test_install_hook_warns_once_about_another_languages_hook
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        lines = echoed { 2.times { MapFilter.install_hook(@root) } }

        assert_equal 1, lines.size
        assert_match(/isn't a shell script/, lines[0])
    end

    def test_install_hook_warns_again_after_another_languages_hook_changes
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        lines = echoed { MapFilter.install_hook(@root) }
        write(".git/hooks/post-commit", "#!/usr/bin/env python\nprint()\n")
        lines += echoed { MapFilter.install_hook(@root) }

        assert_equal 2, lines.size
    end

    def test_install_hook_warns_again_when_it_cannot_record_the_warning
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        FileUtils.mkdir_p(File.join(@root, ".git", MapFilter::HOOK_WARNED))
        lines = echoed { 2.times { MapFilter.install_hook(@root) } }

        assert_equal 2, lines.size
        assert_match(/isn't a shell script/, lines[1])
    end

    def test_install_hook_writes_nothing_without_git
        @git = nil
        lines = echoed { MapFilter.install_hook(@root) }

        refute_path_exists File.join(@root, ".git/hooks/post-commit")
        assert_equal ["Couldn't install the map filter's hook, as git wasn't found"], lines
    end

    def test_install_hook_adds_its_line_after_a_shebang_without_a_newline
        write(".git/hooks/post-commit", "#!/bin/sh")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook
    end

    def test_install_hook_keeps_an_existing_hooks_mode
        skip("Windows keeps no mode bits but read-only") if Gem.win_platform?
        write(".git/hooks/post-commit", "#!/bin/sh\n")
        File.chmod(0o750, File.join(@root, ".git/hooks/post-commit"))
        MapFilter.install_hook(@root)

        assert_equal 0o750, File.stat(File.join(@root, ".git/hooks/post-commit")).mode & 0o777
    end

    def test_install_hook_reports_a_hooks_folder_it_cannot_make
        @hooks = "blocked"
        write("blocked", "a file, not a folder")
        lines = echoed { MapFilter.install_hook(@root) }

        assert_equal 1, lines.size
        assert_match(/\ACouldn't install the map filter's hook: /, lines[0])
    end

    def with_environment(changes)
        saved = changes.keys.to_h { |key| [key, ENV.fetch(key, nil)] }
        changes.each { |key, value| ENV[key] = value }
        yield
    ensure
        saved.each { |key, value| ENV[key] = value }
    end

    def test_find_git_prefers_path
        write("bin/git.exe", "git")
        File.chmod(0o755, File.join(@root, "bin/git.exe"))
        write("local/GitHubDesktop/app-3.7.1/resources/app/git/cmd/git.exe", "desktop")

        with_environment("PATH" => File.join(@root, "bin"), "LOCALAPPDATA" => File.join(@root, "local")) do
            assert_equal File.join(@root, "bin", "git.exe"), FIND_GIT.call
        end
    end

    def test_find_git_falls_back_to_the_newest_github_desktop
        ["3.9.0", "3.10.1", "3.10.0"].each do |version|
            write("local/GitHubDesktop/app-#{version}/resources/app/git/cmd/git.exe", "desktop")
        end

        with_environment("PATH" => File.join(@root, "empty"), "LOCALAPPDATA" => File.join(@root, "local")) do
            assert_equal File.join(@root, "local/GitHubDesktop/app-3.10.1/resources/app/git/cmd/git.exe"), FIND_GIT.call
        end
    end

    def test_report_lists_every_map_in_one_message_box
        shown = []
        MapFilter.stub(:print, ->(text) { shown.push(text) }) do
            MapFilter.report({ "Map001.rxdata" => "one", "Map002.rxdata" => "two" })
        end

        assert_equal 1, shown.size
        assert shown[0].end_with?("\n\nMap001.rxdata: one\nMap002.rxdata: two")
    end

    def test_report_explains_a_conflict_it_could_not_merge
        shown = []
        MapFilter.stub(:print, ->(text) { shown.push(text) }) do
            MapFilter.report({ "Map001.rxdata" => "one" }, MapFilter::UNMERGED)
        end

        assert_equal ["#{MapFilter::UNMERGED[1]}\n\nMap001.rxdata: one"], shown
    end

    def test_report_shows_nothing_when_every_map_converted
        MapFilter.stub(:print, ->(_text) { flunk("showed a message box") }) do
            MapFilter.report({})
        end
    end

    # Runs the block with each of names stubbed on MapFilter to raise
    def with_failing(names, &block)
        return yield if names.empty?

        MapFilter.stub(names[0], ->(*) { raise "#{names[0]} broke" }) { with_failing(names[1..], &block) }
    end

    def test_boot_converts_a_text_map_and_stages_it
        with_index(MAP_TEXT)
        write(MAP_PATH, MAP_TEXT)
        MapFilter.boot(@root, nil)

        assert read(MAP_PATH).start_with?(MapFilter::MARSHAL_HEADER)
        assert_equal [[MAP_PATH]], @added
    end

    def test_boot_runs_every_step_after_one_fails
        with_index(MAP_TEXT)
        write(MAP_PATH, MAP_TEXT)
        steps = [:install, :stage_unchanged, :merge_conflicts, :renormalize_binary]
        lines = with_failing(steps) { echoed { MapFilter.boot(@root, :windows) } }

        assert read(MAP_PATH).start_with?(MapFilter::MARSHAL_HEADER)
        assert_equal ["Couldn't install the map filter: install broke",
                      "Couldn't stage the converted maps: stage_unchanged broke",
                      "Couldn't merge the conflicted data files: merge_conflicts broke",
                      "Couldn't store the data files git still has as binary as text: renormalize_binary broke",], lines
    end

    def test_boot_merges_after_converting_fails
        merged = []
        merge = ->(root) { merged.push(root) && [[], {}] }
        lines = MapFilter.stub(:merge_conflicts, merge) { with_failing([:convert_text_maps]) { echoed { MapFilter.boot(@root, nil) } } }

        assert_equal ["Couldn't convert the maps left as text: convert_text_maps broke"], lines
        assert_equal [@root], merged
    end
end
