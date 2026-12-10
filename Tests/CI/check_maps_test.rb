require_relative "../support/test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

# The check runs in a subprocess: it loads rxmap, whose stand-ins for RMXP's classes clash with the
# harness's.
class CheckMapsTest < Minitest::Test
    REPO = File.expand_path("../..", __dir__)
    SCRIPT = File.join(REPO, ".github", "scripts", "check_maps.rb")
    # Built here rather than read from Data/, whose maps are text in a checkout without the filter
    def map_text(tileset = 1)
        layer = "  0 0\n  0 0\n"
        return "rxmap 1\ntileset_id #{tileset}\nautoplay_bgm false\nbgm Audio(\"\", 100, 100)\n" \
               "autoplay_bgs false\nbgs Audio(\"\", 80, 100)\nencounter_step 30\n" \
               "\nLayer 0\n#{layer}\nLayer 1\n#{layer}\nLayer 2\n#{layer}"
    end

    def binary_map
        @binary_map ||= begin
            output, error, status = Open3.capture3(RbConfig.ruby, File.join(REPO, "Tools", "rxmap", "rxmap.rb"), "map", stdin_data: map_text, binmode: true)
            raise "rxmap map failed: #{error}" unless status.success?
            output
        end
    end

    def git(dir, *args, allowed: [0])
        _output, error, status = Open3.capture3("git", "-c", "user.name=Test", "-c", "user.email=test@example.com", *args, chdir: dir, binmode: true)
        raise "git #{args.join(' ')} failed: #{error}" unless allowed.include?(status.exitstatus)
    end

    def run_check(dir)
        output, error, status = Open3.capture3(RbConfig.ruby, SCRIPT, dir, binmode: true)
        raise "check_maps failed: #{error}" unless [0, 1].include?(status.exitstatus) && error.empty?
        return output.force_encoding(Encoding::UTF_8).lines(chomp: true), status.success?
    end

    # The check's output lines and whether it passed, for a repository with these files staged. The
    # filter isn't configured, so git stores each file as it is.
    def check(files, attributes: "*.rxdata filter=rxmap -text\n")
        in_repository(attributes) do |dir|
            write(dir, files)
            git(dir, "add", ".")
            return run_check(dir)
        end
    end

    def in_repository(attributes = "*.rxdata filter=rxmap -text\n", &)
        skip "git isn't installed" unless system("git", "--version", out: File::NULL, err: File::NULL)
        Dir.mktmpdir do |dir|
            git(dir, "init", "-q")
            File.write(File.join(dir, ".gitattributes"), attributes)
            yield dir
        end
    end

    def write(dir, files)
        files.each do |name, data|
            FileUtils.mkdir_p(File.dirname(File.join(dir, name)))
            File.binwrite(File.join(dir, name), data)
        end
    end

    def test_maps_without_the_filter_fail
        assert_equal [["checked 0", ".gitattributes: doesn't give *.rxdata the rxmap filter, but Data/ has maps"], false],
                     check({ "Data/Map001.rxdata" => binary_map }, attributes: "* text=auto\n")
    end

    def test_no_maps_and_no_filter_pass
        assert_equal [["checked 0"], true], check({ "Data/Items.rxdata" => binary_map, "Map001.rxdata" => binary_map }, attributes: "* text=auto\n")
    end

    def test_an_unmerged_map_fails_and_the_rest_are_still_checked
        in_repository do |dir|
            write(dir, { "Data/Map001.rxdata" => map_text, "Data/Map002.rxdata" => binary_map })
            git(dir, "add", ".")
            git(dir, "commit", "-q", "-m", "base")
            git(dir, "checkout", "-q", "-b", "other")
            write(dir, { "Data/Map001.rxdata" => map_text(2) })
            git(dir, "commit", "-q", "-am", "other")
            git(dir, "checkout", "-q", "-")
            write(dir, { "Data/Map001.rxdata" => map_text(3) })
            git(dir, "commit", "-q", "-am", "ours")
            git(dir, "merge", "-q", "other", allowed: [1])

            assert_equal [["checked 2", "Data/Map001.rxdata: unmerged", "Data/Map002.rxdata: stored as binary: commit it where the debug boot has installed the filter"], false],
                         run_check(dir)
        end
    end

    def test_map_text_passes
        assert_equal [["checked 2"], true], check({ "Data/Map001.rxdata" => map_text, "Data/Map 2.rxdata" => map_text })
    end

    def test_a_binary_map_fails
        lines, passed = check({ "Data/Map001.rxdata" => binary_map, "Data/Map002.rxdata" => map_text })

        refute passed
        assert_equal ["checked 2", "Data/Map001.rxdata: stored as binary: commit it where the debug boot has installed the filter"], lines
    end

    def test_a_map_with_conflict_markers_fails
        conflicted = "<<<<<<< ours\n#{map_text}=======\n#{map_text}>>>>>>> theirs\n"
        lines, passed = check({ "Data/Map001.rxdata" => conflicted })

        refute passed
        assert_equal ["checked 1", "Data/Map001.rxdata: has conflict markers"], lines
    end

    def test_text_that_does_not_parse_fails
        lines, passed = check({ "Data/Map001.rxdata" => "rxmap 1\nnonsense\n" })

        refute passed
        assert_equal 2, lines.size
        assert_match(%r{\AData/Map001\.rxdata: doesn't parse: .}, lines[1])
    end

    def test_text_too_deeply_nested_to_parse_fails
        lines, passed = check({ "Data/Map001.rxdata" => "rxmap 1\ntileset_id #{'[' * 100_000}\n" })

        refute passed
        assert_match(%r{\AData/Map001\.rxdata: doesn't parse: stack level too deep}, lines[1])
    end
end
