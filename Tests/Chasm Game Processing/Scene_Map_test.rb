require_relative "../support/test_helper"
require_relative "../support/graphics_folder"
require_relative "scene_map_fakes"

# The map scene keeps a spriteset for each map loaded, and one for what is drawn above them all.
class SceneMapSpritesetsTest < Minitest::Test
    include SceneMapFakes

    def setup
        @maps = [Map.new(1), Map.new(2)]
        $MapFactory = MapFactory.new(@maps)
        @renderer = Renderer.new
        @scene = Scene_Map.allocate
        @scene.instance_variable_set(:@map_renderer, @renderer)
    end

    def teardown
        SceneMapFakes.clear_globals
    end

    def create_spritesets
        Spriteset_Map.stub(:new, ->(map) { Spriteset.new(map) }) do
            Spriteset_Global.stub(:new, -> { Spriteset.new }) { @scene.createSpritesets }
        end
    end

    def spritesets = @scene.instance_variable_get(:@spritesets)

    def test_create_spritesets_makes_one_for_each_map_and_refreshes_the_tiles
        create_spritesets

        assert_equal({ 1 => @maps[0], 2 => @maps[1] }, spritesets.transform_values(&:map))
        assert_equal [@scene], $MapFactory.scenes_started
        assert_equal 1, @renderer.refreshes
    end

    def test_spriteset_is_the_current_map_s
        create_spritesets
        $game_map = @maps[1]

        assert_same @maps[1], @scene.spriteset.map
    end

    def test_spriteset_is_the_first_if_none_is_the_current_map_s
        create_spritesets
        $game_map = Map.new(3)

        assert_same @maps[0], @scene.spriteset.map
    end

    def test_dispose_spritesets_disposes_every_spriteset
        create_spritesets
        disposed = spritesets.values + [@scene.spritesetGlobal]

        @scene.disposeSpritesets

        assert(disposed.all?(&:disposed?))
        assert_empty spritesets
        assert_nil @scene.spritesetGlobal
    end

    def test_dispose_spritesets_skips_a_map_with_none
        create_spritesets
        spritesets[1] = nil

        @scene.disposeSpritesets

        assert_empty spritesets
    end

    def test_dispose_spritesets_needs_no_global_spriteset
        create_spritesets
        @scene.instance_variable_set(:@spritesetGlobal, nil)

        @scene.disposeSpritesets

        assert_empty spritesets
    end

    def test_dispose_spritesets_does_nothing_before_any_are_made
        @scene.disposeSpritesets

        assert_nil spritesets
    end

    def test_force_update_characters_updates_each_map_s_spriteset
        create_spritesets

        @scene.force_update_characters

        assert_equal [1, 1], spritesets.values.map(&:forced)
    end

    def test_update_maps_updates_each_map_and_then_the_factory
        @scene.updateMaps

        assert_equal [1, 1], @maps.map(&:updates)
        assert_equal 1, $MapFactory.scene_updates
    end

    def test_update_spritesets_drops_the_spriteset_of_a_map_no_longer_loaded
        create_spritesets
        gone = spritesets[2]
        @maps.pop

        @scene.updateSpritesets

        assert_predicate gone, :disposed?
        assert_equal [1], spritesets.keys
        assert_equal 2, spritesets[1].updates
    end

    def test_update_spritesets_drops_a_map_no_longer_loaded_with_no_spriteset
        create_spritesets
        spritesets[2] = nil
        @maps.pop

        @scene.updateSpritesets

        assert_equal [1], spritesets.keys
    end

    def test_update_spritesets_makes_one_for_a_map_newly_loaded
        create_spritesets
        @maps.push(Map.new(3))

        Spriteset_Map.stub(:new, ->(map) { Spriteset.new(map) }) { @scene.updateSpritesets }

        assert_equal [1, 2, 3], spritesets.keys
    end
end

# updatemini runs the map while a message is shown, without running events
class SceneMapUpdateMiniTest < Minitest::Test
    include SceneMapFakes

    def setup
        $game_temp = Temp.new(message_window_showing: false)
        $game_map = GameMap.new(1, Screen.new)
        $game_player = Player.new
        $game_system = System.new
        @scene = Scene_Map.allocate
    end

    def teardown
        SceneMapFakes.clear_globals
    end

    def test_updatemini_updates_the_map_and_its_spriteset_and_message_window
        spriteset = Spriteset.new
        window = Spriteset.new
        @scene.instance_variable_set(:@spriteset, spriteset)
        @scene.instance_variable_set(:@message_window, window)
        $game_screen = Screen.new

        @scene.updatemini

        assert_equal [1, 1, 1], [$game_map.updates, spriteset.updates, window.updates]
        assert_equal 1, $game_screen.updates
    end

    def test_updatemini_without_a_screen_updates_the_map_s
        @scene.updatemini

        assert_equal 1, $game_map.screen.updates
        refute $game_temp.message_window_showing
    end
end

# Transferring between maps recreates their sprites. Images both maps use are kept, not loaded again.
class SceneMapRecreateSpritesetsTest < Minitest::Test
    IMAGES = { "Graphics/Tilesets/Town" => [256, 128], "Graphics/Characters/Hiker" => [128, 128] }.freeze

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def setup
        @renderer = TilemapRenderer.new(nil)
        @renderer.add_tileset("Town.png")
        @hiker = RPG::Cache.load_bitmap("Graphics/Characters/", "Hiker.png")
        @scene = Scene_Map.allocate
        @scene.instance_variable_set(:@map_renderer, @renderer)
    end

    # Disposes the old map's images, then loads the new map's, as the spritesets do
    def recreate(new_map_images)
        dispose_old = lambda do
            @renderer.remove_tileset("Town.png")
            @hiker.dispose
        end
        create_new = -> { new_map_images.each(&:call) }
        @scene.stub(:disposeSpritesets, dispose_old) do
            @scene.stub(:createSpritesets, create_new) { @scene.recreateSpritesets }
        end
    end

    def test_an_image_both_maps_use_is_reused
        hiker = nil

        recreate([-> { hiker = RPG::Cache.load_bitmap("Graphics/Characters/", "Hiker.png") }])

        assert_same @hiker, hiker
        refute_predicate @hiker, :disposed?
    end

    def test_a_tileset_both_maps_use_is_reused
        town = @renderer.tilesets["Town.png"]

        recreate([-> { @renderer.add_tileset("Town.png") }])

        assert_same town, @renderer.tilesets["Town.png"]
    end

    def test_images_only_the_old_map_used_are_let_go
        town = @renderer.tilesets["Town.png"]

        recreate([])

        assert_predicate town, :disposed?
        assert_predicate @hiker, :disposed?
    end
end
