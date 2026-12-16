require_relative "../support/test_helper"
require_relative "scene_map_fakes"

class SceneMapTransferTest < Minitest::Test
    include SceneMapFakes

    DEEP_WATER = 5

    def setup
        $game_temp = Temp.new(player_new_map_id: 2, player_new_x: 5, player_new_y: 6, player_new_direction: 4)
        $game_map = GameMap.new(1)
        $game_player = Player.new
        $game_switches = {}
        $MapFactory = MapFactory.new([$game_map])
        $PokemonGlobal = Global.new
        $PokemonTemp = PokemonTemp.new
        @scene = Scene_Map.allocate
        @calls = []
    end

    def teardown
        SceneMapFakes.clear_globals
    end

    # Transfers the player, recording the helpers it calls that reach outside the scene
    def transfer
        record = ->(name) { ->(*) { @calls.push(name) } }
        PBDayNight.stub(:sheduleToneRefresh, nil) do
            @scene.stub(:pbCancelVehicles, record[:cancel_vehicles]) do
                @scene.stub(:autofade, record[:autofade]) do
                    @scene.stub(:pbBridgeOff, nil) do
                        @scene.stub(:pbUpdateVehicle, record[:update_vehicle]) do
                            @scene.stub(:processTimeTravel, nil) do
                                @scene.stub(:recreateSpritesets, record[:recreate_spritesets]) { @scene.transfer_player }
                            end
                        end
                    end
                end
            end
        end
    end

    def test_transfer_sets_up_the_new_map_and_places_the_player_on_it
        transfer

        assert_equal [2], $MapFactory.setups
        assert_equal [5, 6, [:left]], [$game_player.x, $game_player.y, $game_player.turns]
        assert_equal %i[cancel_vehicles autofade recreate_spritesets], @calls
    end

    def test_transfer_within_the_map_sets_up_no_new_one
        $game_temp.player_new_map_id = 1

        transfer

        assert_empty $MapFactory.setups
    end

    def test_transfer_clears_the_player_s_shadows
        spritesetGlobal = Spriteset.new
        @scene.instance_variable_set(:@spritesetGlobal, spritesetGlobal)

        transfer

        assert spritesetGlobal.playersprite.shadows_cleared
    end

    def test_transfer_onto_water_starts_surfing
        $game_map.terrain_id = DEEP_WATER

        transfer

        assert $PokemonGlobal.surfing
        assert_includes @calls, :update_vehicle
    end

    def test_transfer_onto_land_does_not_surf
        transfer

        refute $PokemonGlobal.surfing
    end

    def test_transfer_onto_an_unknown_terrain_does_not_surf
        $game_map.terrain_id = 99

        transfer

        refute $PokemonGlobal.surfing
    end

    def test_transfer_brings_the_followers_after_the_player
        events = [FollowerEvent.new, FollowerEvent.new]
        $PokemonGlobal = Global.new(events)
        $PokemonTemp = PokemonTemp.new(events)

        transfer

        assert_equal [[$game_player, events[0], true], [$game_player, events[1], false]],
                     $PokemonTemp.dependentEvents.follows
    end

    def test_transfer_finishes_a_pending_transition
        $game_temp.transition_processing = true

        transfer

        refute $game_temp.transition_processing
        assert_equal 1, $game_map.autoplays
    end
end

# Moving to another map fades out whatever music or sounds it doesn't play
class SceneMapAutofadeTest < Minitest::Test
    include SceneMapFakes

    MapData = Struct.new(:autoplay_bgm, :bgm, :bgs)

    def setup
        @scene = Scene_Map.allocate
        @map = MapData.new(true, Audio.new("Route"), Audio.new("Wind"))
        @fades = []
    end

    def teardown
        SceneMapFakes.clear_globals
    end

    def autofade(bgm, bgs = nil, night: false)
        $game_system = System.new(playing_bgm: bgm && Audio.new(bgm), playing_bgs: bgs && Audio.new(bgs))
        PBDayNight.stub(:isNight?, night) do
            @scene.stub(:load_data, @map) do
                @scene.stub(:pbBGMFade, ->(_time) { @fades.push(:bgm) }) do
                    @scene.stub(:pbBGSFade, ->(_time) { @fades.push(:bgs) }) { @scene.autofade(2) }
                end
            end
        end
        return @fades
    end

    def test_music_other_than_the_map_s_fades
        assert_equal [:bgm], autofade("Cave")
    end

    def test_the_map_s_own_music_carries_on
        assert_empty autofade("Route")
    end

    def test_at_night_the_map_s_night_music_carries_on
        assert_empty autofade("Route_n", night: true)
    end

    def test_at_night_music_other_than_the_map_s_fades
        assert_equal [:bgm], autofade("Cave", night: true)
    end

    def test_music_carries_on_into_a_map_that_plays_none_itself
        @map.autoplay_bgm = false

        assert_empty autofade("Cave")
    end

    def test_sounds_other_than_the_map_s_fade
        assert_equal [:bgs], autofade(nil, "Rain")
    end

    def test_nothing_playing_loads_no_map
        $game_system = System.new

        @scene.stub(:load_data, -> { flunk "loaded the map" }) { @scene.autofade(2) }

        assert_empty @fades
    end
end

class SceneMapCallSaveTest < Minitest::Test
    include SceneMapFakes

    Trainer = Struct.new(:name)

    def setup
        $game_temp = Temp.new(save_calling: true)
        $Trainer = Trainer.new("Val")
        @scene = Scene_Map.allocate
        @messages = []
    end

    def teardown
        SceneMapFakes.clear_globals
    end

    def call_save(saved)
        @scene.stub(:pbSEPlay, nil) do
            @scene.stub(:properlySave, saved) do
                @scene.stub(:pbMessage, ->(text) { @messages.push(text) }) { @scene.call_save }
            end
        end
    end

    def test_a_save_says_who_saved
        call_save(true)

        assert_equal ["\\se[]Val saved the game.\\me[GUI save game]"], @messages
        refute $game_temp.save_calling
    end

    def test_a_failed_save_says_so
        call_save(false)

        assert_equal ["\\se[]Save failed.\\wtnp[30]"], @messages
    end
end
