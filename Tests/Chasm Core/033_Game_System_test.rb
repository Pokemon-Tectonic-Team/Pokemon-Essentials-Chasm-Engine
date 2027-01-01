require_relative "../support/test_helper"

class GameSystemTest < Minitest::Test
    AudioFile = Struct.new(:name, :volume, :pitch)

    class CutSceneEvent
        attr_reader :id, :starts

        def initialize
            @id = 7
            @starts = 0
        end

        def start
            @starts += 1
        end
    end

    def setup
        @system = Game_System.new
        @data_system = $data_system
        $data_system = Struct.new(:battle_bgm, :battle_end_me, :windowskin_name).new("battle.ogg", "end.ogg", "skin")
    end

    def teardown
        $data_system = @data_system
    end

    def test_a_new_system_has_its_defaults
        assert_attributes({ timer: 0, timer_working: false, save_disabled: false, menu_disabled: false,
                            encounter_disabled: false, message_position: 2, message_frame: 0, save_count: 0 }, @system)
    end

    def test_update_counts_the_timer_down_while_working
        @system.timer = 5
        @system.timer_working = true
        @system.update

        assert_equal 4, @system.timer
    end

    def test_update_leaves_a_stopped_timer
        @system.timer = 5
        @system.update

        assert_equal 5, @system.timer
    end

    def test_update_leaves_a_zero_timer
        @system.timer_working = true
        @system.update

        assert_equal 0, @system.timer
    end

    def test_update_ends_a_cut_scene_event_on_the_special_button
        event = CutSceneEvent.new
        interpreter = @system.map_interpreter
        interpreter.stub(:get_character, ->(_id) { event }) do
            interpreter.stub(:pbSetSelfSwitch, ->(*) {}) do
                interpreter.stub(:command_end, -> {}) do
                    Input.stub(:trigger?, ->(button) { button == Input::SPECIAL }) do
                        @system.stub(:pbCurrentEventCommentInput, ->(_elements, _trigger) { true }) { @system.update }
                    end
                end
            end
        end

        assert_equal 1, event.starts
    end

    def test_battle_bgm_falls_back_to_the_system_data
        assert_equal "battle.ogg", @system.battle_bgm
    end

    def test_battle_bgm_keeps_its_override
        @system.battle_bgm = "custom.ogg"

        assert_equal "custom.ogg", @system.battle_bgm
    end

    def test_battle_end_me_falls_back_to_the_system_data
        assert_equal "end.ogg", @system.battle_end_me
    end

    def test_windowskin_name_falls_back_to_the_system_data
        assert_equal "skin", @system.windowskin_name
    end

    def test_windowskin_name_keeps_its_override
        @system.windowskin_name = "custom"

        assert_equal "custom", @system.windowskin_name
    end

    def test_playing_a_bgm_remembers_it_even_without_the_file
        @system.bgm_play(AudioFile.new("missing", 80, 100))

        assert_equal "missing", @system.playing_bgm.name
    end

    def test_get_playing_bgm_returns_a_copy
        @system.bgm_play(AudioFile.new("song", 80, 100))
        copy = @system.getPlayingBGM

        refute_same @system.playing_bgm, copy
        assert_equal "song", copy.name
    end

    def test_memorize_and_restore_bring_the_bgm_back
        @system.bgm_play(AudioFile.new("song", 80, 100))
        @system.bgm_memorize
        @system.bgm_stop

        assert_nil @system.playing_bgm
        @system.bgm_restore

        assert_equal "song", @system.playing_bgm.name
    end

    def test_resume_replays_from_the_paused_position
        @system.bgm_play(AudioFile.new("song", 80, 100))
        Audio.stub(:bgm_pos, 123) { @system.bgm_pause }
        played = []
        FileTest.stub(:audio_exist?, true) do
            Audio.stub(:bgm_play, ->(*args) { played.push(args) }) do
                @system.bgm_resume(AudioFile.new("song", 80, 100))
            end
        end

        assert_equal [["Audio/BGM/song", (80 * $Options.bgmvolume / 100.0).to_i, 100, 123]], played
    end

    def test_bgm_volume_follows_the_options
        played = []
        FileTest.stub(:audio_exist?, true) do
            Audio.stub(:bgm_play, ->(*args) { played.push(args) }) do
                @system.bgm_play(AudioFile.new("song", 80, 100))
            end
        end

        assert_equal (80 * $Options.bgmvolume / 100.0).to_i, played[0][1]
    end

    def test_fading_the_bgm_clears_it
        @system.bgm_play(AudioFile.new("song", 80, 100))
        faded = []
        Audio.stub(:bgm_fade, ->(ms) { faded.push(ms) }) { @system.bgm_fade(1.5) }

        assert_nil @system.playing_bgm
        assert_equal [1500], faded
    end

    def test_bgs_play_and_stop
        @system.bgs_play(AudioFile.new("wind", 80, 100))

        assert_equal "wind", @system.playing_bgs.name
        @system.bgs_stop

        assert_nil @system.playing_bgs
    end

    def test_se_play_skips_a_missing_file
        played = []
        Audio.stub(:se_play, ->(*) { played.push(1) }) { @system.se_play(AudioFile.new("missing", 80, 100)) }

        assert_empty played
    end

    def test_me_play_skips_a_missing_file
        played = []
        Audio.stub(:me_play, ->(*) { played.push(1) }) { @system.me_play(AudioFile.new("missing", 80, 100)) }

        assert_empty played
    end

    def test_a_default_bgm_plays_when_the_requested_one_is_empty
        @system.setDefaultBGM(AudioFile.new("default", 80, 100))
        played = []
        FileTest.stub(:audio_exist?, true) do
            Audio.stub(:bgm_play, ->(*args) { played.push(args[0]) }) do
                @system.bgm_play(AudioFile.new("", 80, 100))
            end
        end

        assert_equal ["Audio/BGM/default"], played
    end
end
