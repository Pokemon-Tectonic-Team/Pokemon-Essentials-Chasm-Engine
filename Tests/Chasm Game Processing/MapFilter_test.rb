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
        MapFilter.install(@root)

        copies = ["rxmap.exe", "rxmap.rb", "x64-msvcrt-ruby310.dll"].map { |name| read(".git/#{name}") }

        assert_equal ["launcher", "converter", "ruby"], copies
    end

    def test_install_points_git_at_the_copied_launcher
        MapFilter.install(@root)

        assert_equal launcher_command, git_config("filter.rxmap.process")
        assert_equal "true", git_config("filter.rxmap.required")
        assert_equal "false", git_config("core.bare")
    end

    def test_install_quotes_a_path_for_both_git_and_its_shell
        FileUtils.mv(@root, "#{@root} it's #1; ok")
        @root = "#{@root} it's #1; ok"
        MapFilter.install(@root)

        quoted = @root.gsub("'") { "'\\''" }

        assert_equal "'#{quoted}/.git/rxmap.exe' process", git_config("filter.rxmap.process")
    end

    def test_install_replaces_an_old_filter_section_and_keeps_the_rest
        write(".git/config", "#{CORE}[filter \"rxmap\"]\n\tclean = old\n[user]\n\tname = someone")
        MapFilter.install(@root)

        expected = "#{CORE}[user]\n\tname = someone\n#{MapFilter.section(File.join(@root, '.git', 'rxmap.exe'))}"

        assert_equal expected, read(".git/config")
    end

    def test_install_leaves_an_installed_filter_untouched
        MapFilter.install(@root)
        config = File.join(@root, ".git", "config")
        File.utime(Time.at(0), Time.at(0), config)
        MapFilter.install(@root)

        assert_equal Time.at(0), File.mtime(config)
    end

    def test_install_replaces_a_copy_when_its_source_changes
        MapFilter.install(@root)
        write("Tools/rxmap/rxmap.rb", "newer converter")
        MapFilter.install(@root)

        assert_equal "newer converter", read(".git/rxmap.rb")
    end

    def test_install_finds_a_linked_worktrees_common_git_folder
        write("main/.git/config", CORE)
        write("main/.git/worktrees/side/commondir", "../..\n")
        FileUtils.remove_entry(File.join(@root, ".git"))
        write(".git", "gitdir: main/.git/worktrees/side\n")
        MapFilter.install(@root)

        assert_equal launcher_command("main/.git"), git_config("filter.rxmap.process", "main/.git")
        assert_equal "converter", read("main/.git/rxmap.rb")
    end

    def test_install_uses_a_submodules_own_git_folder
        write("parent/.git/modules/game/config", CORE)
        FileUtils.remove_entry(File.join(@root, ".git"))
        write(".git", "gitdir: parent/.git/modules/game\n")
        MapFilter.install(@root)

        assert_equal launcher_command("parent/.git/modules/game"),
                     git_config("filter.rxmap.process", "parent/.git/modules/game")
    end

    def test_install_keeps_a_configs_crlf_lines
        write(".git/config", "[core]\r\n\tbare = false\r\n")
        MapFilter.install(@root)

        assert read(".git/config").start_with?("[core]\r\n\tbare = false\r\n[filter")
    end

    def test_install_does_nothing_without_the_converter
        File.delete(File.join(@root, "Tools", "rxmap", "rxmap.rb"))
        MapFilter.install(@root)

        assert_equal CORE, read(".git/config")
        refute_path_exists File.join(@root, ".git", "rxmap.exe")
    end

    def test_install_leaves_a_config_git_has_locked
        write(".git/config.lock", "git's")
        MapFilter.install(@root)

        assert_equal CORE, read(".git/config")
        assert_equal "git's", read(".git/config.lock")
    end
end
