require_relative "../../support/test_helper"
require_relative "../../support/graphics_folder"

# RPG::Cache counts the users of each image, and disposes it once the last one does.
class RPGCacheTest < Minitest::Test
    IMAGES = {
        "Graphics/Pictures/Orb" => [64, 64], "Graphics/Pictures/Gem" => [64, 64], "Graphics/Transitions/Fade" => [64, 64]
    }.freeze
    FOLDER = "Graphics/Pictures/".freeze

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def load(name, hue = 0) = RPG::Cache.load_bitmap(FOLDER, "#{name}.png", hue)

    def test_an_image_in_use_is_shared
        orb = load("Orb")

        assert_same orb, load("Orb")
        orb.dispose

        refute_predicate orb, :disposed?
    end

    def test_a_hued_image_is_shared_apart_from_the_unhued_one
        hued = load("Orb", 90)

        assert_same hued, load("Orb", 90)
        refute_same hued, load("Orb")
    end

    def test_loading_a_hued_image_leaves_no_use_of_the_unhued_one
        load("Orb", 90)

        assert_nil RPG::Cache.fromCache("#{FOLDER}Orb.png")
    end

    def test_loading_a_hued_image_keeps_an_unhued_one_in_use
        orb = load("Orb")
        load("Orb", 90)

        refute_predicate orb, :disposed?
    end

    def test_clear_forgets_all_but_retained_images
        orb = load("Orb")
        gem = load("Gem")
        RPG::Cache.retain(FOLDER, "Gem.png")

        RPG::Cache.clear

        refute_same orb, load("Orb")
        assert_same gem, load("Gem")
    end

    def test_hold_loaded_reuses_an_image_disposed_and_loaded_again
        orb = load("Orb")

        RPG::Cache.hold_loaded do
            orb.dispose

            assert_same orb, load("Orb")
        end

        assert_equal 1, orb.refcount
    end

    def test_hold_loaded_lets_go_of_an_image_not_loaded_again
        orb = load("Orb")

        RPG::Cache.hold_loaded { orb.dispose }

        assert_predicate orb, :disposed?
    end

    def test_an_image_with_no_filename_is_blank
        blank = RPG::Cache.load_bitmap(FOLDER, "")

        assert_equal [32, 32, nil], [blank.width, blank.height, blank.path]
    end

    def test_a_transition_is_loaded_from_its_folder
        assert_equal "Graphics/Transitions/Fade.png", RPG::Cache.transition("Fade.png").path
    end

    def test_an_entry_with_no_image_is_not_found
        RPG::Cache.setKey("Lost", nil)

        assert_nil RPG::Cache.fromCache("Lost")
    end

    def test_debug_writes_each_entry_s_state
        load("Orb").dispose
        load("Gem")
        RPG::Cache.setKey("Lost", nil)

        RPG::Cache.debug

        assert_equal "#{FOLDER}Orb.png (disposed)\r\n#{FOLDER}Gem.png (1, 64x64)\r\nLost (nil)\r\n",
                     File.binread(Dir["cache_*.txt"].first)
    end
end

# A tile comes from the map's own copy of its tileset if the map has one loaded, as loading it
# again takes long enough to stutter.
class RPGCacheTileTest < Minitest::Test
    IMAGES = { "Graphics/Tilesets/Town" => [256, 128], "Graphics/Tilesets/Cave" => [256, 128] }.freeze
    FIRST_TILE = TilemapRenderer::TILESET_START_ID

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def setup
        @renderer = TilemapRenderer.new(nil)
        @renderer.add_tileset("Town.png")
        $scene = Scene_Map.allocate
        $scene.instance_variable_set(:@map_renderer, @renderer)
    end

    def teardown
        $scene = nil
    end

    def test_a_tile_is_drawn_from_the_map_s_tileset
        tile = RPG::Cache.tile("Town.png", FIRST_TILE, 0)

        sources = tile.blts.map { |blt| blt[2] }

        assert_equal [@renderer.tilesets["Town.png"]], sources
    end

    def test_a_tile_of_a_tileset_the_map_lacks_is_loaded_from_its_own
        cave = Bitmap.new(256, 128)

        tile = RPG::Cache.tileEx("Cave.png", FIRST_TILE + 1, 0) { cave }

        blts = tile.blts.map { |x, y, source, rect| [x, y, source, [rect.x, rect.y, rect.width, rect.height]] }

        assert_equal [[0, 0, cave, [32, 0, 32, 32]]], blts
    end

    def test_a_tile_is_loaded_from_its_tileset_before_the_map_draws_any
        $scene = Scene_Map.allocate
        town = Bitmap.new(256, 128)

        tile = RPG::Cache.tileEx("Town.png", FIRST_TILE, 0) { town }
        sources = tile.blts.map { |blt| blt[2] }

        assert_equal [town], sources
    end

    def test_a_tile_is_loaded_from_its_tileset_off_the_map
        $scene = nil
        town = Bitmap.new(256, 128)

        tile = RPG::Cache.tileEx("Town.png", FIRST_TILE, 0) { town }

        sources = tile.blts.map { |blt| blt[2] }

        assert_equal [town], sources
    end
end
