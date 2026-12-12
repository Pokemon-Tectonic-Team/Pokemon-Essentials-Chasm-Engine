require_relative "../support/test_helper"
require "fileutils"
require "open3"
require "rbconfig"
require "tmpdir"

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

    # The round trip script's output lines for one map file holding data
    def round_trip_script(data)
        Dir.mktmpdir do |dir|
            File.binwrite(File.join(dir, "Map001.rxdata"), data)
            output, error, status = Open3.capture3(RbConfig.ruby, File.join(__dir__, "rxmap_roundtrip.rb"), dir)
            raise "round trip script failed: #{error}" unless status.success?

            return output.lines(chomp: true)
        end
    end

    def test_round_trip_reads_a_map_stored_as_text
        canonical, = rxmap("text", rxmap("map", map_text).first)

        assert_equal ["checked 1"], round_trip_script(canonical)
    end

    def test_round_trip_reports_stored_text_that_isnt_canonical
        canonical, = rxmap("text", rxmap("map", map_text).first)

        assert_equal ["checked 1", "Map001.rxdata: stored text isn't canonical"], round_trip_script(canonical.sub("\nEvent", "\n\nEvent"))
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

    def test_an_integer_the_encoder_wouldnt_write_is_rejected
        assert_includes decode_error(map_text.sub("encounter_step 30", "encounter_step 030")), "line 7: unknown value 030"
        assert_includes decode_error(map_text.sub("encounter_step 30", "encounter_step -0")), "line 7: unknown value -0"
    end

    def test_a_float_the_encoder_wouldnt_write_is_rejected
        ["01.5", "1.50", "1e5", "1.0e+5", "1.0e+005", "100000.0e0", "0.30000000000000001"].each do |float|
            assert_includes decode_error(map_text("Wait #{float}")), "line 11: unknown value #{float}"
        end
    end

    def test_a_double_the_encoder_wouldnt_write_is_rejected
        ["1.0", "1.50", "1e5", "1.0e+005"].each do |double|
            assert_includes decode_error(map_text("ScreenTone Tone(#{double}, 0, 0, 0), 20")), "line 11: expected a number"
        end
    end

    def test_a_cel_value_or_flash_color_the_encoder_wouldnt_write_is_rejected
        assert_includes decode_error(ANIMATIONS_TEXT.sub(" 1 1\n", " 1 1.50\n")), "line 16: a cel's value 1.50 isn't a number"
        assert_includes decode_error(ANIMATIONS_TEXT.sub("255 255 255 255\n", "255 255 255 255.0\n")), "line 5: expected a number in flash"
    end

    def test_a_tile_number_with_a_leading_zero_is_rejected
        assert_includes decode_error(map_text.sub("  1 2", "  01 2")), "a tile row isn't numbers"
        assert_includes decode_error(map_text.sub("Layer 1", "Layer 01")), "unexpected line"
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

    def test_an_event_position_that_isnt_integers_is_rejected
        assert_includes decode_error(map_text.sub("at 2,3", "at 2.5,3")), "line 9: expected an integer"
        assert_includes decode_error(map_text.sub("at 2,3", "at 2,nil")), "line 9: expected an integer"
    end

    def test_a_negative_command_or_step_code_is_rejected
        assert_includes decode_error(map_text("-5 1")), "line 11: expected a name"
        assert_includes decode_error(map_text("move_route repeat true, skippable true", "  Step -3")), "line 12: expected a name"
    end

    def test_move_route_flags_that_arent_true_or_false_are_rejected
        assert_includes decode_error(map_text("move_route repeat 1, skippable false")), "line 11: expected true or false"
        assert_includes decode_error(map_text("MoveRoute -1, repeat true, skippable nil")), "line 11: expected true or false"
    end

    def test_text_from_a_newer_converter_is_rejected
        assert_includes decode_error(map_text.sub("rxmap 1", "rxmap 2")), "written by rxmap 2"
    end

    COMMON_TEXT = <<~TEXT.freeze
        rxcommon 1

        CommonEvent 1 ""

        CommonEvent 2 "Healing"
          trigger 1
          switch_id 154
          If 12, "x"
            MoveRoute -1, repeat false, skippable false
              Step TurnDown
            Exit
          EndIf
          Text "Done."
    TEXT

    def test_common_events_round_trip_with_their_empty_slots
        assert_equal COMMON_TEXT, round_trip(COMMON_TEXT)
    end

    def test_common_event_defaults_are_left_out
        text = COMMON_TEXT.sub("CommonEvent 1 \"\"\n", "CommonEvent 1 \"\"\n  trigger 0\n  switch_id 1\n")

        assert_equal COMMON_TEXT, round_trip(text)
    end

    def test_a_common_event_out_of_order_is_rejected
        assert_includes decode_error(COMMON_TEXT.sub("CommonEvent 2", "CommonEvent 3")), "common event 3 should be common event 2"
    end

    def test_a_map_field_in_a_common_event_is_rejected
        assert_includes decode_error(COMMON_TEXT.sub("  trigger 1", "  move_route repeat true, skippable false")), "unknown field move_route"
    end

    INFO_TEXT = <<~TEXT.freeze
        rxinfos 1

        Map 3 "Town" expanded scroll 320 240
          Map 1 "Caf\xC3\xA9" scroll 640 -12
            Map 7 "Cellar" scroll 0 0
          Map 2 "Gym" scroll 512 463
        Map 4 "Route" scroll 320 240
    TEXT

    # Ruby on the text's decoded data, `decoded`, and its output
    def decoded_script(text, ruby)
        script = "require #{RXMAP.dump}\ndecoded = Marshal.load(RxMap.to_map($stdin.read))\n#{ruby}"
        output, error, status = Open3.capture3(RbConfig.ruby, "-e", script, stdin_data: text, binmode: true)
        return output, error, status.success?
    end

    def test_map_infos_round_trip
        assert_equal INFO_TEXT, round_trip(INFO_TEXT)
    end

    def test_map_infos_take_order_and_parent_from_the_tree
        ruby = "decoded.keys.sort.each { |id| i = decoded[id]; puts [id, i.instance_variable_get(:@order), " \
               "i.instance_variable_get(:@parent_id), i.instance_variable_get(:@expanded)].join(' ') }"
        output, error, success = decoded_script(INFO_TEXT, ruby)
        raise error unless success

        assert_equal ["1 2 3 false", "2 4 3 false", "3 1 0 true", "4 5 0 false", "7 3 1 false"], output.lines(chomp: true)
    end

    def test_map_infos_whose_order_isnt_the_trees_are_rejected
        _output, error, success = decoded_script(INFO_TEXT, "decoded[2].instance_variable_set(:@order, 9); RxMap.to_text(Marshal.dump(decoded))")

        refute success
        assert_includes error, "map 2 has order 9 but is map 4 in the tree"
    end

    def test_a_map_info_indented_too_far_is_rejected
        assert_includes decode_error(INFO_TEXT.sub("  Map 1", "    Map 1")), "line 4: indented below no map"
    end

    def test_a_duplicate_map_info_is_rejected
        assert_includes decode_error(INFO_TEXT.sub("Map 4", "Map 2")), "map 2 appears twice"
    end

    def test_a_map_info_id_or_scroll_that_isnt_the_encoders_is_rejected
        assert_includes decode_error(INFO_TEXT.sub("Map 4", "Map 0")), "line 7: map 0 isn't a positive ID"
        assert_includes decode_error(INFO_TEXT.sub("scroll 0 0", "scroll 0 0.5")), "line 5: expected an integer"
    end

    TILESET_TEXT = <<~TEXT.freeze
        rxtiles 1

        Tileset 1 ""

        Tileset 2 "Outside"
          tileset_name "Outside"
          autotile_names ["Water", "", "", "", "", "", "Lava"]
          fog_opacity 100
          Passages
            autotiles 15 0 0 0 0 0 64
            0: 0 0 0 0 0 0 0 0
            1: 15 15 15 0 15 15 15 15
          Priorities
            0: 0 0 0 1 0 0 0 0
            1: 2 2 2 2 2 2 2 2
          TerrainTags
            autotiles 7 0 0 0 0 0 2
            0: 35 36 37 38 40 41 42 43
            1: 0 0 0 0 0 0 0 0
    TEXT

    # A table of the decoded tilesets as Ruby, given as its tileset ID and instance variable
    def tileset_table(id, ivar)
        return "decoded[#{id}].instance_variable_get(:#{ivar}).instance_variable_get(:@data).unpack('@20v*')"
    end

    def test_tilesets_round_trip_with_their_empty_slots
        assert_equal TILESET_TEXT, round_trip(TILESET_TEXT)
    end

    def test_tileset_defaults_are_left_out
        text = TILESET_TEXT.sub("Tileset 1 \"\"\n", "Tileset 1 \"\"\n  fog_zoom 200\n  autotile_names [\"\", \"\", \"\", \"\", \"\", \"\", \"\"]\n")

        assert_equal TILESET_TEXT, round_trip(text)
    end

    def test_tileset_autotiles_fill_their_blocks_and_the_blank_tile_has_priority_5
        ruby = "p #{tileset_table(2, :@passages)}.values_at(0, 47, 48, 95, 96, 383, 384, 392, 399, 400)\n" \
               "p #{tileset_table(2, :@priorities)}.values_at(0, 1, 48)\n" \
               "p #{tileset_table(1, :@terrain_tags)}.size"
        output, error, success = decoded_script(TILESET_TEXT, ruby)
        raise error unless success

        assert_equal ["[0, 0, 15, 15, 0, 64, 0, 15, 15, nil]", "[5, 0, 0]", "384"], output.lines(chomp: true)
    end

    def test_tilesets_dont_share_their_default_autotile_names
        ruby = "a = decoded[1].instance_variable_get(:@autotile_names)\n" \
               "a[0] << \"x\"\np decoded[3].instance_variable_get(:@autotile_names)[0]"
        output, error, success = decoded_script("#{TILESET_TEXT}\nTileset 3 \"\"\n", ruby)
        raise error unless success

        assert_equal ["\"\""], output.lines(chomp: true)
    end

    def test_tileset_tables_with_different_row_counts_are_rejected
        assert_includes decode_error(TILESET_TEXT.sub("    1: 2 2 2 2 2 2 2 2\n", "")), "tileset 2: Priorities has 1 rows, not 2"
    end

    def test_a_tileset_row_out_of_order_is_rejected
        assert_includes decode_error(TILESET_TEXT.sub("    1: 15", "    2: 15")), "line 12: row 2 should be row 1"
    end

    def test_encoding_rejects_an_autotile_whose_values_differ
        ruby = "t = decoded[2].instance_variable_get(:@terrain_tags); d = t.instance_variable_get(:@data).dup\n" \
               "d[20 + (2 * 50), 2] = [9].pack('v'); t.instance_variable_set(:@data, d)\nRxMap.to_text(Marshal.dump(decoded))"
        _output, error, success = decoded_script(TILESET_TEXT, ruby)

        refute success
        assert_includes error, "tileset 2: TerrainTags differs within autotile 1"
    end

    # Shared with MapFilter_test.rb. Read without carriage returns, which a checkout may add.
    SYSTEM_TEXT = File.read(File.join(__dir__, "rxmap_system.txt"), encoding: "UTF-8").gsub("\r\n", "\n").freeze

    def test_system_round_trips
        assert_equal SYSTEM_TEXT, round_trip(SYSTEM_TEXT)
    end

    def test_system_names_fill_their_empty_slots
        ruby = "p decoded.instance_variable_get(:@switches)\np decoded.instance_variable_get(:@variables)"
        output, error, success = decoded_script(SYSTEM_TEXT, ruby)
        raise error unless success

        assert_equal ['[nil, "Starting over", "", "", "s:tsOn?(\"A\")", ""]', '[nil, "", "Temp Move Choice", ""]'],
                     output.lines(chomp: true)
    end

    def test_system_magic_number_follows_the_text_and_edit_map_id_is_the_start_map
        ruby = "p decoded.instance_variable_get(:@magic_number)\np decoded.instance_variable_get(:@edit_map_id)"
        first, error, success = decoded_script(SYSTEM_TEXT, ruby)
        raise error unless success
        again, = decoded_script(SYSTEM_TEXT.gsub("\n", "\r\n"), ruby)
        renamed, = decoded_script(SYSTEM_TEXT.sub("Starting over", "Starting again"), ruby)

        assert_equal first, again
        refute_equal first.lines[0], renamed.lines[0]
        assert_equal "3", first.lines(chomp: true)[1]
    end

    def test_a_system_name_out_of_order_is_rejected
        assert_includes decode_error(SYSTEM_TEXT.sub("  4 \"s:", "  1 \"s:")), "line 56: 1 should come after 1"
    end

    def test_a_system_name_beyond_its_slots_is_rejected
        assert_includes decode_error(SYSTEM_TEXT.sub("  2 \"Temp", "  4 \"Temp")), "4 is beyond the 3 slots"
    end

    def test_a_system_missing_a_field_is_rejected
        assert_includes decode_error(SYSTEM_TEXT.sub("battler_hue 0\n", "")), "System lacks battler_hue"
    end

    def test_a_system_field_after_the_names_is_rejected
        assert_includes decode_error("#{SYSTEM_TEXT}battler_hue 0\n"), "battler_hue after the names"
    end

    def test_test_battlers_that_arent_integers_are_rejected
        assert_includes decode_error(SYSTEM_TEXT.sub("test_battlers [[1, 5, 0, 0, 0, 0, 2]]", "test_battlers 1")), "test_battlers isn't an array"
        assert_includes decode_error(SYSTEM_TEXT.sub("0, 0, 2]]", "0, 0, nil]]")), "a test battler isn't 7 integers"
    end

    ANIMATIONS_TEXT = <<~TEXT.freeze
        rxanims 1

        Animation "Common:Sleep"
          graphic "Sleep.png" hue 0 position 2 scope 0 targets 1
          Timing frame 0 type 0 name "Snore.wav" volume 80 pitch 95 bg_x nil bg_y nil opacity nil red nil green nil blue nil alpha nil duration 5 flash 0 5 255 255 255 255
          Timing frame 3 type 2 name "" volume 80 pitch 100 bg_x 0 bg_y 0 opacity 255 red nil green nil blue nil alpha nil duration 10 flash 1 5 255 0 0 127.5
          Frame slots 4
            0: 128 224 100 0 0 0 1 -1 255 100 0 0 0 0 0 0 0 0 1 0 0 0 0 1 2
            2: 96.5 212 100 0 0 0 1 0 255 100 0 0 0 0 0 0 0 0 0 0 0 0 0 1 2
          Frame

        Animation "Common:Sleep"
          graphic "" hue 30 position 4 scope 0 id 23
          Timing frame 0 type 0 name "Old.wav" volume 80 pitch 100 flash 0 5 255 255 255 255
          Frame
            1: 384 96 100 0 0 0 1 -2 255 100 0 0 0 0 0 0 0 0 1 0 0 0 0 1 1
    TEXT

    def test_animations_round_trip
        assert_equal ANIMATIONS_TEXT, round_trip(ANIMATIONS_TEXT)
    end

    def test_animations_keep_slots_missing_fields_and_cels_unused_values
        ruby = "a, b = decoded.instance_variable_get(:@array)\n" \
               "p decoded.instance_variable_get(:@selected), a.instance_variable_get(:@id), b.instance_variable_get(:@id)\n" \
               "p b.instance_variable_defined?(:@targets), b.instance_variable_get(:@timing)[0].instance_variable_defined?(:@bgX)\n" \
               "f = a.instance_variable_get(:@array)\np f[0].size, f[0][1], f[0][0][9, 3], f[1]"
        output, error, success = decoded_script(ANIMATIONS_TEXT, ruby)
        raise error unless success

        assert_equal ["0", "-1", "23", "false", "false", "4", "nil", "[nil, nil, 100]", "[]"], output.lines(chomp: true)
    end

    def test_a_cel_with_too_few_values_is_rejected
        assert_includes decode_error(ANIMATIONS_TEXT.sub(" 1 1\n", " 1\n")), "line 16: a cel has 24 values, not 25"
    end

    def test_a_cel_value_or_flash_color_that_isnt_a_number_is_rejected
        assert_includes decode_error(ANIMATIONS_TEXT.sub(" 1 1\n", " 1 nil\n")), "line 16: a cel's value nil isn't a number"
        assert_includes decode_error(ANIMATIONS_TEXT.sub("255 255 255 255\n", "255 255 255 nil\n")), "line 5: expected a number in flash"
    end

    def test_a_cel_slot_out_of_order_is_rejected
        assert_includes decode_error(ANIMATIONS_TEXT.sub("    2: 96.5", "    0: 96.5")), "slot 0 should come after slot 0"
    end

    def test_a_frame_with_fewer_slots_than_its_cels_is_rejected
        assert_includes decode_error(ANIMATIONS_TEXT.sub("slots 4", "slots 2")), "animation 0: frame 0 has 2 slots, but a cel in slot 2"
    end

    def test_a_timing_after_a_frame_is_rejected
        text = ANIMATIONS_TEXT.sub("    1: 384", "  Timing frame 0 type 0 name \"\" volume 80 pitch 100 flash 0 5 0 0 0 0\n    1: 384")

        assert_includes decode_error(text), "a timing after a frame"
    end

    def test_a_timing_missing_a_field_is_rejected
        assert_includes decode_error(ANIMATIONS_TEXT.sub("\"Old.wav\" volume 80 ", "\"Old.wav\" ")), "animation 1: a timing lacks volume"
    end

    def test_encoding_rejects_a_cel_using_an_unused_value
        _output, error, success = decoded_script(ANIMATIONS_TEXT, "decoded.instance_variable_get(:@array)[1].instance_variable_get(:@array)[0][1][9] = 0\n" \
                                                                  "RxMap.to_text(Marshal.dump(decoded))")

        refute success
        assert_includes error, "animation 1: frame 0, slot 1: a cel isn't 27 values with 9 and 10 nil"
    end

    MAP_ANIMATIONS_TEXT = <<~TEXT.freeze
        rxmapanims 1

        Animation 1 "Exclaim bubble"
          animation_name "Follower_Emote1" animation_hue 0 position 0
          Timing frame 0 condition 0 se Audio("FollowEmote", 90, 100) flash 0 5 255 255 255 127.5
          Frame
            0: 3 0 -16 100 0 0 255 1
            1: -1 8 -16 100 0 0 255 0
          Frame

        Animation 2 ""
          animation_name "" animation_hue 30 position 1
          Frame
            0: 5 -32768 32767 100 0 1 255 1
    TEXT

    def test_map_animations_round_trip
        assert_equal MAP_ANIMATIONS_TEXT, round_trip(MAP_ANIMATIONS_TEXT)
    end

    def test_map_animations_keep_cels_as_a_table_column_each
        ruby = "_, a, b = decoded\n" \
               "p a.instance_variable_get(:@frame_max), b.instance_variable_get(:@id)\n" \
               "f = a.instance_variable_get(:@frames)\n" \
               "p f.map { |frame| frame.instance_variable_get(:@cell_max) }\n" \
               "p f[0].instance_variable_get(:@cell_data)._dump(0).unpack('V5s<*')"
        output, error, success = decoded_script(MAP_ANIMATIONS_TEXT, ruby)
        raise error unless success

        assert_equal ["2", "2", "[2, 0]", "[2, 2, 8, 1, 16, 3, -1, 0, 8, -16, -16, 100, 100, 0, 0, 0, 0, 255, 255, 1, 0]"],
                     output.lines(chomp: true)
    end

    def test_a_map_animation_out_of_order_is_rejected
        assert_includes decode_error(MAP_ANIMATIONS_TEXT.sub("Animation 2", "Animation 3")), "animation 3 should be animation 2"
    end

    def test_a_map_animation_cel_with_too_few_values_is_rejected
        assert_includes decode_error(MAP_ANIMATIONS_TEXT.sub(" 255 0\n", " 255\n")), "line 8: unexpected line"
    end

    def test_a_map_animation_cel_slot_out_of_order_is_rejected
        assert_includes decode_error(MAP_ANIMATIONS_TEXT.sub("    1: -1", "    2: -1")), "slot 2 should be slot 1"
    end

    def test_a_map_animation_cel_value_beyond_16_bits_is_rejected
        assert_includes decode_error(MAP_ANIMATIONS_TEXT.sub("32767", "32768")), "32768 doesn't fit 16 bits"
    end

    def test_a_map_animation_timing_after_a_frame_is_rejected
        text = MAP_ANIMATIONS_TEXT.sub("    0: 5", "  Timing frame 0 condition 0 se Audio(\"\", 80, 100) flash 0 5 0 0 0 0\n    0: 5")

        assert_includes decode_error(text), "a timing after a frame"
    end

    def test_a_map_animation_timing_missing_a_field_is_rejected
        assert_includes decode_error(MAP_ANIMATIONS_TEXT.sub("condition 0 ", "")), "animation 1: a timing lacks condition"
    end

    def test_encoding_rejects_a_map_animation_whose_frame_max_differs
        _output, error, success = decoded_script(MAP_ANIMATIONS_TEXT, "decoded[2].instance_variable_set(:@frame_max, 2)\n" \
                                                                      "RxMap.to_text(Marshal.dump(decoded))")

        refute success
        assert_includes error, "animation 2: its frame_max isn't its 1 frames"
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

    CONFLICTED = "<<<<<<<\nrxmap 1\n=======\nrxmap 1\n>>>>>>> theirs\n".freeze
    TOO_DEEP = "rxmap 1\ntileset_id #{'[' * 100_000}\n".freeze

    def packet(data)
        return format("%04x", data.bytesize + 4) + data
    end

    def packet_list(*lines)
        return "#{lines.map { |line| packet("#{line}\n") }.join}0000"
    end

    def packet_content(data)
        return "#{data.b.scan(/.{1,65516}/mn).map { |chunk| packet(chunk) }.join}0000".b
    end

    # The packets between each flush of git's protocol
    def packet_lists(output)
        lists = [[]]
        until output.empty?
            size = output[0, 4].to_i(16)

            assert_operator size, :<=, 65_520
            if size == 0
                lists << []
                output = output[4..]
            else
                lists.last << output[4, size - 4]
                output = output[size..]
            end
        end
        lists.pop
        return lists
    end

    # rxmap's filter process given these [command, content] requests, as git would send them: its
    # [status, content] responses, and its error text
    def filter(*requests)
        input = packet_list("git-filter-client", "version=2") + packet_list("capability=clean", "capability=smudge", "capability=delay")
        requests.each { |command, data| input += packet_list("command=#{command}", "pathname=Data/Map001.rxdata") + packet_content(data) }
        output, error, status = Open3.capture3(RbConfig.ruby, RXMAP, "process", stdin_data: input.b, binmode: true)
        raise "rxmap process failed: #{error}" unless status.success?

        lists = packet_lists(output)

        assert_equal [["git-filter-server\n", "version=2\n"], ["capability=clean\n", "capability=smudge\n"]], lists.shift(2)
        responses = []
        until lists.empty?
            status_line = lists.shift
            if status_line == ["status=success\n"]
                responses << [:success, lists.shift.join]

                assert_equal [], lists.shift
            else
                responses << [status_line, nil]
            end
        end
        return responses, error
    end

    def test_filter_smudges_text_to_a_map_and_cleans_it_back
        text = map_text("Wait 4")
        map, = rxmap("map", text)

        responses, = filter(["smudge", text], ["clean", map])

        assert_equal [[:success, map], [:success, text.b]], responses
    end

    def test_filter_sends_a_map_larger_than_a_packet
        text = map_text(*["Wait 4"] * 10_000)
        map, = rxmap("map", text)

        responses, = filter(["clean", map], ["smudge", text])

        assert_equal [[:success, text.b], [:success, map]], responses
    end

    def test_filter_passes_conflicted_text_through_both_ways
        responses, = filter(["clean", CONFLICTED], ["smudge", CONFLICTED])

        assert_equal [[:success, CONFLICTED]] * 2, responses
    end

    def test_filter_cleans_resolved_text_to_its_canonical_form
        text = map_text("trigger 1", "graphic.direction 8")

        responses, = filter(["clean", text])

        assert_equal [[:success, map_text("graphic.direction 8", "trigger 1")]], responses
    end

    def test_filter_passes_text_that_does_not_parse_through_clean
        text = map_text("NotACommand")

        responses, = filter(["clean", text])

        assert_equal [[:success, text.b]], responses
    end

    def test_filter_passes_a_map_stored_as_binary_through_smudge
        map, = rxmap("map", map_text)

        responses, = filter(["smudge", map])

        assert_equal [[:success, map]], responses
    end

    def test_filter_passes_an_empty_file_through_smudge
        responses, = filter(["smudge", ""])

        assert_equal [[:success, ""]], responses
    end

    def test_a_binary_marshal_cannot_load_is_reported_without_a_backtrace
        # nil with an instance variable, which Marshal.load fails on with a FrozenError
        _output, error, success = rxmap("text", "\x04\bI0\x06:\x07@xi\x06".b)

        refute success
        assert_equal "rxmap: not a tracked data file: can't modify frozen NilClass: nil", error.chomp
    end

    def test_filter_reports_a_failed_smudge_and_serves_the_next_file
        text = map_text

        responses, error = filter(["smudge", map_text("NotACommand")], ["smudge", text])

        assert_equal [["status=error\n"], nil], responses[0]
        assert_equal :success, responses[1][0]
        assert_match(%r{rxmap: Data/Map001\.rxdata: .*unknown command NotACommand}, error)
    end

    def test_filter_reports_a_smudge_too_deeply_nested_to_parse_and_serves_the_next_file
        text = map_text

        responses, error = filter(["smudge", TOO_DEEP], ["smudge", text])

        assert_equal [["status=error\n"], nil], responses[0]
        assert_equal :success, responses[1][0]
        assert_includes error, "rxmap: Data/Map001.rxdata: stack level too deep"
    end

    def test_filter_passes_text_too_deeply_nested_to_parse_through_clean
        responses, error = filter(["clean", TOO_DEEP])

        assert_equal [[:success, TOO_DEEP.b]], responses
        assert_includes error, "rxmap: Data/Map001.rxdata: stored as it is: stack level too deep"
    end

    def test_text_too_deeply_nested_to_parse_is_reported_without_a_backtrace
        _output, error, success = rxmap("map", TOO_DEEP)

        refute success
        assert_equal "rxmap: stack level too deep", error.chomp
    end

    def test_filter_reports_text_that_clean_stores_as_it_is
        _responses, error = filter(["clean", map_text("NotACommand")])

        assert_includes error, "rxmap: Data/Map001.rxdata: stored as it is: "
    end

    # git's output and error text, and its exit status, which must be one of these
    def git(dir, *args, allowed: [0])
        output, error, status = Open3.capture3("git", *args, chdir: dir, binmode: true)
        raise "git #{args.join(' ')} failed: #{error}" unless allowed.include?(status.exitstatus)
        return output, error, status.exitstatus
    end

    # A temporary repository with the filter configured and this map added, and the error text of
    # adding it
    def in_git_repository(map, filter: "\"#{RbConfig.ruby}\" \"#{RXMAP}\" process")
        skip "git isn't installed" unless system("git", "--version", out: File::NULL, err: File::NULL)
        Dir.mktmpdir do |dir|
            git(dir, "init", "-q")
            git(dir, "config", "filter.rxmap.process", filter)
            git(dir, "config", "filter.rxmap.required", "true")
            # As on Windows, under the repository's text=auto: without -text git warns that it will
            # turn the map text's line endings to CRLF. CRLF here too, or git warns about this file
            # instead where File.write keeps LF, as on Linux
            git(dir, "config", "core.autocrlf", "true")
            File.binwrite(File.join(dir, ".gitattributes"), "* text=auto\r\n*.rxdata filter=rxmap -text\r\n")
            File.binwrite(File.join(dir, "Map001.rxdata"), map)
            _output, error, = git(dir, "add", ".")
            yield dir, File.join(dir, "Map001.rxdata"), error
        end
    end

    def test_git_stores_maps_as_text_and_checks_them_out_as_maps
        text = map_text("Wait 4")
        map, = rxmap("map", text)

        in_git_repository(map) do |dir, path, error|
            stored, = git(dir, "show", ":Map001.rxdata")
            File.delete(path)
            git(dir, "checkout", "--", "Map001.rxdata")

            assert_equal "", error
            assert_equal text.b, stored
            assert_equal map, File.binread(path)
        end
    end

    def test_git_diff_shows_a_conflicted_map_rather_than_failing
        in_git_repository(rxmap("map", map_text)[0]) do |dir, path|
            File.binwrite(path, CONFLICTED)
            _output, _error, status = git(dir, "diff", "--quiet", allowed: [0, 1])

            assert_equal 1, status
        end
    end

    # A folder holding only the launcher, the converter and the game's Ruby library, as the
    # filter's installed copy does, and the launcher's path there
    def with_launcher
        files = if Gem.win_platform?
                    ["Tools/rxmap/rxmap.exe", "x64-msvcrt-ruby310.dll"]
                elsif RUBY_PLATFORM.start_with?("x86_64-linux")
                    ["Tools/rxmap/rxmap", "lib64/libruby.so.3.1", "lib64/libcrypt.so.1"]
                else
                    skip "the launchers run only on Windows and x86-64 Linux"
                end
        Dir.mktmpdir do |dir|
            (files + ["Tools/rxmap/rxmap.rb"]).each { |file| FileUtils.cp(File.join(REPO, file), dir) }
            yield File.join(dir, File.basename(files[0]))
        end
    end

    def test_the_launcher_converts_a_map_as_the_converter_does
        text = map_text("Wait 4")
        map, = rxmap("map", text)

        with_launcher do |launcher|
            output, error, status = Open3.capture3(launcher, "text", stdin_data: map, binmode: true)

            assert_equal "", error
            assert_predicate status, :success?
            assert_equal text.b, output
        end
    end

    def test_the_launcher_passes_on_a_failed_conversion
        with_launcher do |launcher|
            _output, error, status = Open3.capture3(launcher, "map", stdin_data: "not a map", binmode: true)

            refute_predicate status, :success?
            refute_empty error
        end
    end

    def test_git_runs_the_filter_through_the_launcher
        text = map_text("Wait 4")
        map, = rxmap("map", text)

        with_launcher do |launcher|
            in_git_repository(map, filter: "\"#{launcher}\" process") do |dir, path, error|
                stored, = git(dir, "show", ":Map001.rxdata")
                File.delete(path)
                git(dir, "checkout", "--", "Map001.rxdata")

                assert_equal "", error
                assert_equal text.b, stored
                assert_equal map, File.binread(path)
            end
        end
    end
end
