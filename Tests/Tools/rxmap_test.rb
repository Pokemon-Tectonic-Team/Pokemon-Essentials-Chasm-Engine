require_relative "../support/test_helper"
require "open3"
require "rbconfig"

# rxmap runs in a subprocess: it loads maps through its own stand-ins for RMXP's classes, and the
# harness's Color and Tone have no _load.
class RxMapTest < Minitest::Test
    REPO = File.expand_path("../..", __dir__)
    RXMAP = File.join(REPO, "Tools", "rxmap", "rxmap.rb")

    HEADER = <<~TEXT.freeze
        rxmap 1
        tileset_id 1
        autoplay_bgm false
        bgm Audio("", 100, 100)
        autoplay_bgs false
        bgs Audio("", 80, 100)
        encounter_step 30
    TEXT

    TILES = <<~TEXT.freeze

        Layer 0
          1 2
          3 4

        Layer 1
          0 0
          0 0

        Layer 2
          0 0
          0 0
    TEXT

    # A map whose one event has one page with these lines
    def map_text(*page_lines)
        page = page_lines.map { |line| "    #{line}\n" }.join
        return "#{HEADER}\nEvent 1 \"sign\" at 2,3\n  Page\n#{page}#{TILES}"
    end

    # rxmap's output and error text, and whether it succeeded
    def rxmap(command, input)
        output, error, status = Open3.capture3(RbConfig.ruby, RXMAP, command, stdin_data: input, binmode: true)
        return output, error, status.success?
    end

    # The text, decoded to a map and written back
    def round_trip(text)
        map, error, success = rxmap("map", text)
        raise "rxmap map failed: #{error}" unless success
        output, error, success = rxmap("text", map)
        raise "rxmap text failed: #{error}" unless success
        return output.force_encoding(Encoding::UTF_8)
    end

    def decode_error(text)
        _map, error, success = rxmap("map", text)
        raise "rxmap map succeeded" if success
        return error
    end

    def test_every_map_in_data_round_trips
        output, error, status = Open3.capture3(RbConfig.ruby, File.join(__dir__, "rxmap_roundtrip.rb"), File.join(REPO, "Data"))
        raise "round trip script failed: #{error}" unless status.success?

        checked, *failures = output.lines(chomp: true)

        assert_match(/\Achecked [1-9]/, checked)
        assert_empty failures
    end

    def test_commands_blocks_and_move_routes_round_trip
        text = map_text(
            "move_route repeat false, skippable true",
            "  Step Up",
            "  Step Wait 4",
            "Choices [\"Run.\", \"Fight.\"], 1",
            "When 0, \"Run.\"",
            "  MoveRoute -1, repeat false, skippable false",
            "    Step TurnDown",
            "    Step 46 \"x\"",
            "  WaitForMove",
            "When 1, \"Fight.\"",
            "EndChoices",
            "If 0, 1, 0",
            "  Exit",
            "Else",
            "EndIf",
            "999 1, [2, nil]"
        )

        assert_equal text, round_trip(text)
    end

    def test_strings_keep_every_byte
        text = map_text("Text \"a\\\"b\\\\c\\nd\\x01\\x7F é – \\xFF\\xE3\"")

        assert_equal text, round_trip(text)
    end

    def test_numbers_keep_their_type_and_doubles_survive_exactly
        text = map_text("ScreenTone Tone(-0.5, 0.1, -0, 1.0e+20), 20", "Wait 1.0")

        assert_equal text, round_trip(text)
    end

    def test_written_defaults_are_left_out_and_fields_ordered
        text = map_text("trigger 1", "condition.self_switch_ch \"A\"", "graphic.direction 8", "move_route repeat true, skippable false")

        assert_equal map_text("graphic.direction 8", "trigger 1"), round_trip(text)
    end

    def test_a_number_that_has_a_name_is_rejected
        assert_includes decode_error(map_text("101 \"x\"")), "line 11: command 101 should be written as Text"
    end

    def test_a_duplicate_event_is_rejected
        text = map_text.sub(TILES, "\nEvent 1 \"copy\" at 0,0\n#{TILES}")

        assert_includes decode_error(text), "event 1 appears twice"
    end

    def test_layers_of_different_shapes_are_rejected
        assert_includes decode_error(map_text.sub("  0 0\n\nLayer 2", "\nLayer 2")), "rows differ"
    end

    def test_a_step_without_a_move_route_is_rejected
        assert_includes decode_error(map_text("Wait 4", "  Step Up")), "a step without a move route above it"
    end

    def test_text_from_a_newer_converter_is_rejected
        assert_includes decode_error(map_text.sub("rxmap 1", "rxmap 2")), "written by rxmap 2"
    end

    # The error from encoding the text's map after a change to its one page, given as Ruby on `page`
    def encode_error(text, change)
        script = <<~RUBY
            require #{RXMAP.dump}
            map = Marshal.load(RxMap.to_map($stdin.read))
            page = map.instance_variable_get(:@events)[1].instance_variable_get(:@pages)[0]
            #{change}
            RxMap.to_text(Marshal.dump(map))
        RUBY
        _output, error, status = Open3.capture3(RbConfig.ruby, "-e", script, stdin_data: text, binmode: true)
        raise "encoding succeeded" if status.success?
        return error
    end

    def test_encoding_names_the_event_and_page_of_an_unexpected_instance_variable
        error = encode_error(map_text("Wait 4"), "page.instance_variable_set(:@extra, 1)")

        assert_includes error, "event 1, page 1: RPG::Event::Page has unexpected @extra"
    end

    def test_encoding_rejects_an_empty_command_before_a_choices_first_branch
        text = map_text("Choices [\"Yes\"], 0", "When 0, \"Yes\"", "EndChoices")
        change = "list = page.instance_variable_get(:@list); list.insert(1, list.last.dup.tap { |c| c.instance_variable_set(:@indent, 1) })"

        assert_includes encode_error(text, change), "command 3 ends a block with an empty command before it"
    end
end
