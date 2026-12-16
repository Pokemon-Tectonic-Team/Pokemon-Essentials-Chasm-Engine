require_relative "../support/test_helper"
require "open3"
require_relative "../../.github/scripts/check_maps"

# Git never runs: answer_git answers for it. The map has no Tone or Color, so the converter's stand-ins
# and the harness's classes are enough to load the converter in this process.
class CheckMapsTest < Minitest::Test
    LAYER = "  0 0\n  0 0\n".freeze
    MAP_TEXT = "rxmap 1\ntileset_id 1\nautoplay_bgm false\nbgm Audio(\"\", 100, 100)\n" \
               "autoplay_bgs false\nbgs Audio(\"\", 80, 100)\nencounter_step 30\n" \
               "\nLayer 0\n#{LAYER}\nLayer 1\n#{LAYER}\nLayer 2\n#{LAYER}".freeze
    BINARY = "stored as binary: commit it where the debug boot has installed the filter".freeze

    Status = Struct.new(:success?)

    def run(...)
        Open3.stub(:capture3, method(:answer_git)) { super }
    end

    def setup
        # Each path's content, and the paths .gitattributes filters, which may be unmerged
        @files = {}
        @filtered = nil
        @unmerged = []
        @succeeds = true
    end

    # git's answer, from the index the test set: its files' IDs are their positions
    def answer_git(_git, command, *arguments, stdin_data: "", **)
        output = case command
                 when "ls-files" then arguments.include?("-s") ? staged_entries : @files.keys.map { |path| "#{path}\0" }.join
                 when "cat-file" then stdin_data.lines(chomp: true).map { |id| blob(id) }.join
                 end
        return output, "git's error", Status.new(@succeeds)
    end

    def staged_entries
        return (@filtered || @files.keys).flat_map do |path|
            stages = @unmerged.include?(path) ? [1, 2, 3] : [0]
            stages.map { |stage| "100644 #{@files.keys.index(path)} #{stage}\t#{path}\0" }
        end.join
    end

    def blob(id)
        content = @files.values[id.to_i]
        return content ? "#{id} blob #{content.bytesize}\n#{content}\n".b : "#{id} missing\n"
    end

    def test_map_text_passes
        @files = { "Data/Map001.rxdata" => MAP_TEXT, "Data/Map 2.rxdata" => MAP_TEXT }

        assert_equal [["Data/Map001.rxdata", nil], ["Data/Map 2.rxdata", nil]], CheckMaps.check(".")
    end

    def test_a_binary_map_fails_beside_one_that_passes
        @files = { "Data/Map001.rxdata" => RxMap.to_map(MAP_TEXT), "Data/Map002.rxdata" => MAP_TEXT }

        assert_equal [["Data/Map001.rxdata", BINARY], ["Data/Map002.rxdata", nil]], CheckMaps.check(".")
    end

    def test_an_unmerged_map_fails_and_the_rest_are_still_checked
        @files = { "Data/Map001.rxdata" => MAP_TEXT, "Data/Map002.rxdata" => RxMap.to_map(MAP_TEXT) }
        @unmerged = ["Data/Map001.rxdata"]

        assert_equal [["Data/Map001.rxdata", "unmerged"], ["Data/Map002.rxdata", BINARY]], CheckMaps.check(".")
    end

    def test_maps_without_the_filter_fail
        @files = { "Data/Map001.rxdata" => MAP_TEXT }
        @filtered = []

        assert_equal [CheckMaps::UNFILTERED], CheckMaps.check(".")
    end

    def test_no_maps_and_no_filter_pass
        @files = { "Data/Items.rxdata" => "items" }
        @filtered = []

        assert_empty CheckMaps.check(".")
    end

    def test_a_failed_git_command_raises
        @succeeds = false

        error = assert_raises(RuntimeError) { CheckMaps.check(".") }
        assert_equal "git ls-files failed: git's error", error.message
    end

    def test_a_missing_blob_raises
        error = assert_raises(RuntimeError) { CheckMaps.blobs(".", ["7"]) }

        assert_equal "git cat-file has no blob 7", error.message
    end

    def test_a_map_with_conflict_markers_fails
        assert_equal "has conflict markers", CheckMaps.problem("<<<<<<< ours\n#{MAP_TEXT}=======\n#{MAP_TEXT}>>>>>>> theirs\n")
    end

    def test_text_that_does_not_parse_fails
        assert_match(/\Adoesn't parse: ./, CheckMaps.problem("rxmap 1\nnonsense\n"))
    end

    def test_text_too_deeply_nested_to_parse_fails
        assert_match(/\Adoesn't parse: stack level too deep/, CheckMaps.problem("rxmap 1\ntileset_id #{'[' * 100_000}\n"))
    end
end
