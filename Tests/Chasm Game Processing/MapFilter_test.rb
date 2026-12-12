require_relative "../support/test_helper"
require "fileutils"
require "open3"
require "tmpdir"

class MapFilterTest < Minitest::Test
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

    # The value git itself reads from the config file
    def git_config(key, git_dir = ".git")
        output, status = Open3.capture2("git", "config", "--file", File.join(@root, git_dir, "config"), "--get", key)
        flunk("git can't read #{key}") unless status.success?
        return output.chomp
    end

    def launcher_command(git_dir = ".git")
        return "'#{File.join(@root, git_dir, 'rxmap.exe')}' process"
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

        assert_equal "'#{File.join(@root, '.git', 'rxmap')}' process", git_config("filter.rxmap.process")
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

        assert_equal launcher_command, git_config("filter.rxmap.process")
        assert_equal "true", git_config("filter.rxmap.required")
        assert_equal "false", git_config("core.bare")
    end

    def test_install_quotes_a_path_for_both_git_and_its_shell
        FileUtils.mv(@root, "#{@root} it's #1; ok")
        @root = "#{@root} it's #1; ok"
        MapFilter.install(@root, :windows)

        quoted = @root.gsub("'") { "'\\''" }

        assert_equal "'#{quoted}/.git/rxmap.exe' process", git_config("filter.rxmap.process")
    end

    def test_install_replaces_an_old_filter_section_and_keeps_the_rest
        write(".git/config", "#{CORE}[filter \"rxmap\"]\n\tclean = old\n[user]\n\tname = someone")
        MapFilter.install(@root, :windows)

        expected = "#{CORE}[user]\n\tname = someone\n#{MapFilter.section(File.join(@root, '.git', 'rxmap.exe'))}"

        assert_equal expected, read(".git/config")
    end

    # A repository git itself recognises, unlike setup's lone config
    def init_git
        FileUtils.remove_entry(File.join(@root, ".git"))
        git("init", "--quiet")
    end

    # Its value in the repository's config, or nil where unset
    def renormalize
        output, status = Open3.capture2("git", "-C", @root, "config", "--get", "merge.renormalize")
        return status.success? ? output.chomp : nil
    end

    def test_install_has_git_merge_data_files_as_text
        init_git
        MapFilter.install(@root, :windows)

        assert_equal "true", renormalize
    end

    def test_install_keeps_a_users_own_renormalize
        init_git
        git("config", "merge.renormalize", "false")
        MapFilter.install(@root, :windows)

        assert_equal "false", renormalize
    end

    def test_install_sets_renormalize_only_with_the_filter_config_written
        init_git
        write(".git/config.lock", "git's")
        MapFilter.install(@root, :windows)
        File.delete(File.join(@root, ".git", "config.lock"))

        assert_nil renormalize
    end

    def test_install_sets_the_filter_without_git_but_not_renormalize
        init_git
        lines = MapFilter.stub(:find_git, nil) { echoed { MapFilter.install(@root, :windows) } }

        assert_equal launcher_command, git_config("filter.rxmap.process")
        assert_nil renormalize
        assert_equal ["Couldn't install the map filter's hook, as git wasn't found"], lines
    end

    def test_install_leaves_an_installed_filter_untouched
        init_git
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
        MapFilter.install(@root, :windows)

        assert_equal launcher_command("main/.git"), git_config("filter.rxmap.process", "main/.git")
        assert_equal "converter", read("main/.git/rxmap.rb")
    end

    def test_install_uses_a_submodules_own_git_folder
        write("parent/.git/modules/game/config", CORE)
        FileUtils.remove_entry(File.join(@root, ".git"))
        write(".git", "gitdir: parent/.git/modules/game\n")
        MapFilter.install(@root, :windows)

        assert_equal launcher_command("parent/.git/modules/game"),
                     git_config("filter.rxmap.process", "parent/.git/modules/game")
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

    def git(*arguments, input: "")
        output, status = Open3.capture2("git", "-C", @root, *arguments, stdin_data: input, binmode: true)
        flunk("git #{arguments.join(' ')} failed") unless status.success?
        return output
    end

    # A repository whose filter runs the converter on this Ruby, as rxmap.exe would on the game's
    def init_repository
        with_real_converter
        FileUtils.remove_entry(File.join(@root, ".git"))
        git("init", "--quiet")
        git("config", "filter.rxmap.process", "'#{RbConfig.ruby}' '#{File.join(@root, 'Tools/rxmap/rxmap.rb')}' process")
        git("config", "filter.rxmap.required", "true")
        write(".gitattributes", "*.rxdata filter=rxmap -text\n")
    end

    # A repository whose index holds index_text for Data/Map001.rxdata at each of stages. The
    # working tree has the text map, converted.
    def with_repository(index_text, stages: [0], map: MAP_TEXT)
        init_repository
        id = git("hash-object", "-w", "--stdin", input: index_text).strip
        git("update-index", "--index-info", input: stages.map { |stage| "100644 #{id} #{stage}\tData/Map001.rxdata\n" }.join)
        write("Data/Map001.rxdata", map)

        assert_equal ["Map001.rxdata"], MapFilter.convert_text_maps(@root)[0]
    end

    def index_text
        return git("cat-file", "blob", ":Data/Map001.rxdata")
    end

    def test_stage_unchanged_stages_a_converted_map_whose_text_equals_the_index
        with_repository(MAP_TEXT)

        assert_equal ["Map001.rxdata"], MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        # Added, as there's no commit yet, and with nothing left unstaged
        assert_equal "A  Data/Map001.rxdata\n", git("status", "--porcelain", "--", "Data")
        assert_equal MAP_TEXT, index_text
    end

    def test_stage_unchanged_compares_text_beyond_ascii
        accented = MAP_TEXT.sub('bgm Audio(""', 'bgm Audio("Café"')
        with_repository(accented, map: accented)

        assert_equal ["Map001.rxdata"], MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
    end

    def test_stage_unchanged_leaves_a_map_with_other_changes
        changed = MAP_TEXT.sub("tileset_id 1\n", "tileset_id 2\n")
        with_repository(changed)

        assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        assert_equal changed, index_text
    end

    def test_stage_unchanged_leaves_an_unmerged_map
        with_repository(MAP_TEXT, stages: [1, 2, 3])

        assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
        assert_equal 3, git("ls-files", "--stage", "--", "Data/Map001.rxdata").lines.size
    end

    def test_stage_unchanged_reports_a_missing_git
        with_repository(MAP_TEXT)
        lines = MapFilter.stub(:find_git, nil) { echoed { assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"]) } }

        assert_equal ["Couldn't stage the converted maps, as git wasn't found"], lines
    end

    def test_stage_unchanged_leaves_a_map_it_cannot_read
        with_repository(MAP_TEXT)
        write("Data/Map001.rxdata", "not a map")
        lines = echoed { assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"]) }

        assert_equal 1, lines.size
        assert_match(/\ACouldn't compare Map001.rxdata with git's copy: /, lines[0])
    end

    def test_stage_unchanged_needs_the_filter_installed
        with_repository(MAP_TEXT)
        git("config", "--remove-section", "filter.rxmap")

        assert_empty MapFilter.stage_unchanged(@root, ["Map001.rxdata"])
    end

    # A repository whose index stores Data/Map001.rxdata as binary, from MAP_TEXT, as a merged
    # branch from before the filter does. The working tree has map, as text, converted.
    def with_binary_index(map: MAP_TEXT)
        init_repository
        load(File.join(@root, MapFilter::CONVERTER)) unless defined?(::RxMap)
        id = git("hash-object", "-w", "--stdin", input: RxMap.to_map(MAP_TEXT)).strip
        git("update-index", "--add", "--cacheinfo", "100644,#{id},Data/Map001.rxdata")
        write("Data/Map001.rxdata", RxMap.to_map(map))
    end

    def test_renormalize_binary_stores_an_unchanged_binary_map_as_text
        with_binary_index

        assert_equal ["Map001.rxdata"], MapFilter.renormalize_binary(@root)
        assert_equal MAP_TEXT, index_text
        assert_equal "A  Data/Map001.rxdata\n", git("status", "--porcelain", "--", "Data")
    end

    def test_renormalize_binary_leaves_a_map_with_other_changes
        with_binary_index(map: MAP_TEXT.sub("tileset_id 1\n", "tileset_id 2\n"))

        assert_empty MapFilter.renormalize_binary(@root)
        assert index_text.start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_renormalize_binary_leaves_a_deleted_map
        with_binary_index
        File.delete(File.join(@root, "Data/Map001.rxdata"))

        assert_empty MapFilter.renormalize_binary(@root)
    end

    def test_renormalize_binary_leaves_files_gitattributes_does_not_filter
        with_binary_index
        write(".gitattributes", "* text=auto\n")

        assert_empty MapFilter.renormalize_binary(@root)
        assert index_text.start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_renormalize_binary_needs_the_filter_installed
        with_binary_index
        git("config", "--remove-section", "filter.rxmap")

        assert_empty MapFilter.renormalize_binary(@root)
    end

    TILESET_2 = MAP_TEXT.sub("tileset_id 1\n", "tileset_id 2\n").freeze
    TILESET_3 = MAP_TEXT.sub("tileset_id 1\n", "tileset_id 3\n").freeze
    STEPS_20 = MAP_TEXT.sub("encounter_step 30\n", "encounter_step 20\n").freeze

    # A repository mid-merge, with Data/Map001.rxdata conflicted: its base and this side binary,
    # as before the filter, and the other side's text, as after it. The working tree has this
    # side's version, as git leaves a binary conflict. With migrated, the sides swap formats, as when
    # a branch from before the filter merges into one after it.
    def with_conflict(base, ours, theirs, migrated: false)
        init_repository
        load(File.join(@root, MapFilter::CONVERTER)) unless defined?(::RxMap)
        versions = migrated ? [RxMap.to_map(base), ours, RxMap.to_map(theirs)] : [RxMap.to_map(base), RxMap.to_map(ours), theirs]
        ids = versions.map { |data| git("hash-object", "-w", "--stdin", input: data).strip }
        git("update-index", "--index-info", input: ids.each_with_index.map { |id, index| "100644 #{id} #{index + 1}\tData/Map001.rxdata\n" }.join)
        write("Data/Map001.rxdata", RxMap.to_map(ours))
    end

    def test_merge_conflicts_keeps_this_side_when_the_other_only_changed_the_format
        with_conflict(MAP_TEXT, TILESET_2, MAP_TEXT)

        assert_equal [["Map001.rxdata"], {}], MapFilter.merge_conflicts(@root)
        assert_equal TILESET_2, index_text
        # Added, as there's no commit yet; resolved, with nothing left unstaged
        assert_equal "A  Data/Map001.rxdata\n", git("status", "--porcelain", "--", "Data")
    end

    def test_merge_conflicts_combines_both_sides_changes
        with_conflict(MAP_TEXT, TILESET_2, STEPS_20)

        assert_equal [["Map001.rxdata"], {}], MapFilter.merge_conflicts(@root)
        assert_equal TILESET_2.sub("encounter_step 30\n", "encounter_step 20\n"), index_text
    end

    def test_merge_conflicts_merges_an_older_binary_branch_into_text
        with_conflict(MAP_TEXT, TILESET_2, STEPS_20, migrated: true)

        assert_equal [["Map001.rxdata"], {}], MapFilter.merge_conflicts(@root)
        assert_equal TILESET_2.sub("encounter_step 30\n", "encounter_step 20\n"), index_text
    end

    def test_merge_conflicts_leaves_changes_to_the_same_part
        with_conflict(MAP_TEXT, TILESET_2, TILESET_3)

        assert_equal [[], { "Map001.rxdata" => "both sides changed the same part" }], MapFilter.merge_conflicts(@root)
        assert_equal 3, git("ls-files", "--stage", "--", "Data/Map001.rxdata").lines.size
        assert_empty Dir.children(File.join(@root, ".git")).grep(/rxmap-merge/)
    end

    def test_merge_conflicts_leaves_a_merge_the_converter_cannot_read
        with_conflict(MAP_TEXT, TILESET_2, MAP_TEXT.sub("encounter_step 30\n", "encounter_step x\n"))
        merged, unmerged = MapFilter.merge_conflicts(@root)

        assert_equal [[], ["Map001.rxdata"]], [merged, unmerged.keys]
        assert_equal 3, git("ls-files", "--stage", "--", "Data/Map001.rxdata").lines.size
        assert_equal RxMap.to_map(TILESET_2), read("Data/Map001.rxdata")
    end

    def test_merge_conflicts_leaves_a_resolution_in_progress
        with_conflict(MAP_TEXT, TILESET_2, STEPS_20)
        write("Data/Map001.rxdata", RxMap.to_map(TILESET_3))

        assert_equal [[], {}], MapFilter.merge_conflicts(@root)
        assert_equal 3, git("ls-files", "--stage", "--", "Data/Map001.rxdata").lines.size
    end

    def test_merge_conflicts_needs_the_filter_installed
        with_conflict(MAP_TEXT, TILESET_2, MAP_TEXT)
        git("config", "--remove-section", "filter.rxmap")

        assert_equal [[], {}], MapFilter.merge_conflicts(@root)
    end

    def test_merge_conflicts_reports_a_missing_converter
        with_conflict(MAP_TEXT, TILESET_2, MAP_TEXT)
        File.delete(File.join(@root, MapFilter::CONVERTER))

        assert_equal [[], { "Map001.rxdata" => "the converter Tools/rxmap/rxmap.rb is missing" }],
                     MapFilter.merge_conflicts(@root)
    end

    def hook(relative = ".git/hooks/post-commit")
        return read(relative)
    end

    def test_install_hook_creates_a_post_commit_hook
        init_repository
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook
    end

    def test_install_hook_adds_its_line_once_right_after_an_existing_hooks_shebang
        init_repository
        write(".git/hooks/post-commit", "#!/usr/bin/env bash\nexit 2\n")
        2.times { MapFilter.install_hook(@root) }

        assert_equal "#!/usr/bin/env bash\n#{MapFilter::HOOK_LINE}exit 2\n", hook
    end

    def test_install_hook_replaces_an_old_line
        init_repository
        write(".git/hooks/post-commit", "#!/bin/sh\nexit 2\nrxmap_hook=old\n")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}exit 2\n", hook
    end

    def test_install_hook_fills_an_empty_hook
        init_repository
        write(".git/hooks/post-commit", "")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook
    end

    def test_install_hook_uses_core_hooks_path
        init_repository
        git("config", "core.hooksPath", "shared hooks")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook("shared hooks/post-commit")
    end

    def test_install_hook_makes_a_missing_hooks_paths_parents
        init_repository
        git("config", "core.hooksPath", "tools/git/hooks")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook("tools/git/hooks/post-commit")
    end

    def test_install_hook_leaves_another_languages_hook
        init_repository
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
        init_repository
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        lines = echoed { 2.times { MapFilter.install_hook(@root) } }

        assert_equal 1, lines.size
        assert_match(/isn't a shell script/, lines[0])
    end

    def test_install_hook_warns_again_after_another_languages_hook_changes
        init_repository
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        lines = echoed { MapFilter.install_hook(@root) }
        write(".git/hooks/post-commit", "#!/usr/bin/env python\nprint()\n")
        lines += echoed { MapFilter.install_hook(@root) }

        assert_equal 2, lines.size
    end

    def test_install_hook_warns_again_when_it_cannot_record_the_warning
        init_repository
        write(".git/hooks/post-commit", "#!/usr/bin/env python\n")
        FileUtils.mkdir_p(File.join(@root, ".git", MapFilter::HOOK_WARNED))
        lines = echoed { 2.times { MapFilter.install_hook(@root) } }

        assert_equal 2, lines.size
        assert_match(/isn't a shell script/, lines[1])
    end

    def test_install_hook_writes_nothing_without_git
        init_repository
        lines = MapFilter.stub(:find_git, nil) { echoed { MapFilter.install_hook(@root) } }

        refute_path_exists File.join(@root, ".git/hooks/post-commit")
        assert_equal ["Couldn't install the map filter's hook, as git wasn't found"], lines
    end

    def test_install_hook_adds_its_line_after_a_shebang_without_a_newline
        init_repository
        write(".git/hooks/post-commit", "#!/bin/sh")
        MapFilter.install_hook(@root)

        assert_equal "#!/bin/sh\n#{MapFilter::HOOK_LINE}", hook
    end

    def test_install_hook_keeps_an_existing_hooks_mode
        skip("Windows keeps no mode bits but read-only") if Gem.win_platform?
        init_repository
        write(".git/hooks/post-commit", "#!/bin/sh\n")
        File.chmod(0o750, File.join(@root, ".git/hooks/post-commit"))
        MapFilter.install_hook(@root)

        assert_equal 0o750, File.stat(File.join(@root, ".git/hooks/post-commit")).mode & 0o777
    end

    def test_install_hook_reports_a_hooks_folder_it_cannot_make
        init_repository
        git("config", "core.hooksPath", "blocked")
        write("blocked", "a file, not a folder")
        lines = echoed { MapFilter.install_hook(@root) }

        assert_equal 1, lines.size
        assert_match(/\ACouldn't install the map filter's hook: /, lines[0])
    end

    # Commits index_text as path, with map left in the working tree, from a repository with the hook
    # installed
    def commit_with_hook(index_text, map, path = "Data/Map001.rxdata")
        init_repository
        write(".git/rxmap-post-commit", File.binread(File.expand_path("../../Tools/rxmap/post-commit", __dir__)))
        MapFilter.install_hook(@root)
        write(path, index_text)
        git("add", path)
        write(path, map)
        git("-c", "user.name=Test", "-c", "user.email=test@example.com", "commit", "--quiet", "-m", "Map")
    end

    def test_hook_converts_a_committed_text_map
        commit_with_hook(MAP_TEXT, MAP_TEXT)

        assert read("Data/Map001.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
        assert_empty git("status", "--porcelain", "--", "Data")
    end

    def test_hook_converts_committed_text_common_events
        common = "rxcommon 1\n\nCommonEvent 1 \"\"\n"
        commit_with_hook(common, common, "Data/CommonEvents.rxdata")

        assert read("Data/CommonEvents.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_hook_converts_committed_text_map_infos
        infos = "rxinfos 1\n\nMap 1 \"Intro\" scroll 320 240\n"
        commit_with_hook(infos, infos, "Data/MapInfos.rxdata")

        assert read("Data/MapInfos.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_hook_converts_committed_text_tilesets
        tilesets = "rxtiles 1\n\nTileset 1 \"\"\n"
        commit_with_hook(tilesets, tilesets, "Data/Tilesets.rxdata")

        assert read("Data/Tilesets.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_hook_converts_committed_text_system
        commit_with_hook(SYSTEM_TEXT, SYSTEM_TEXT, "Data/System.rxdata")

        assert read("Data/System.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_hook_converts_committed_text_animations
        commit_with_hook(ANIMATIONS_TEXT, ANIMATIONS_TEXT, "Data/PkmnAnimations.rxdata")

        assert read("Data/PkmnAnimations.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_hook_converts_committed_text_map_animations
        commit_with_hook(MAP_ANIMATIONS_TEXT, MAP_ANIMATIONS_TEXT, "Data/Animations.rxdata")

        assert read("Data/Animations.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
    end

    def test_hook_leaves_a_text_map_with_other_changes
        changed = MAP_TEXT.sub("tileset_id 1\n", "tileset_id 2\n")
        commit_with_hook(MAP_TEXT, changed)

        assert_equal changed, read("Data/Map001.rxdata")
    end

    def test_hook_leaves_a_map_with_conflict_markers
        conflicted = MAP_TEXT.sub("tileset_id 1\n", "<<<<<<< ours\ntileset_id 1\n=======\ntileset_id 2\n>>>>>>> theirs\n")
        commit_with_hook(conflicted, conflicted)

        assert_equal conflicted, read("Data/Map001.rxdata")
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
            assert_equal File.join(@root, "bin", "git.exe"), MapFilter.find_git
        end
    end

    def test_find_git_falls_back_to_the_newest_github_desktop
        ["3.9.0", "3.10.1", "3.10.0"].each do |version|
            write("local/GitHubDesktop/app-#{version}/resources/app/git/cmd/git.exe", "desktop")
        end

        with_environment("PATH" => File.join(@root, "empty"), "LOCALAPPDATA" => File.join(@root, "local")) do
            assert_equal File.join(@root, "local/GitHubDesktop/app-3.10.1/resources/app/git/cmd/git.exe"), MapFilter.find_git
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

    # A repository whose index holds MAP_TEXT, with the map left in the working tree as text
    def with_text_map_left
        init_repository
        id = git("hash-object", "-w", "--stdin", input: MAP_TEXT).strip
        git("update-index", "--add", "--cacheinfo", "100644,#{id},Data/Map001.rxdata")
        write("Data/Map001.rxdata", MAP_TEXT)
    end

    # Runs the block with each of names stubbed on MapFilter to raise
    def with_failing(names, &block)
        return yield if names.empty?

        MapFilter.stub(names[0], ->(*) { raise "#{names[0]} broke" }) { with_failing(names[1..], &block) }
    end

    def test_boot_converts_a_text_map_and_stages_it
        with_text_map_left
        MapFilter.boot(@root, nil)

        assert read("Data/Map001.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
        assert_equal "A  Data/Map001.rxdata\n", git("status", "--porcelain", "--", "Data")
    end

    def test_boot_runs_every_step_after_one_fails
        with_text_map_left
        steps = [:install, :stage_unchanged, :merge_conflicts, :renormalize_binary]
        lines = with_failing(steps) { echoed { MapFilter.boot(@root, :windows) } }

        assert read("Data/Map001.rxdata").start_with?(MapFilter::MARSHAL_HEADER)
        assert_equal ["Couldn't install the map filter: install broke",
                      "Couldn't stage the converted maps: stage_unchanged broke",
                      "Couldn't merge the conflicted data files: merge_conflicts broke",
                      "Couldn't store the data files git still has as binary as text: renormalize_binary broke",], lines
    end

    def test_boot_merges_after_converting_fails
        with_conflict(MAP_TEXT, TILESET_2, MAP_TEXT)
        lines = with_failing([:convert_text_maps]) { echoed { MapFilter.boot(@root, nil) } }

        assert_equal ["Couldn't convert the maps left as text: convert_text_maps broke"], lines
        assert_equal TILESET_2, index_text
    end
end
