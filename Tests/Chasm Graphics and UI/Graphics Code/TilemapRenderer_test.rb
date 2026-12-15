require_relative "../../support/test_helper"
require_relative "../../support/graphics_folder"

class TilesetBitmapsTest < Minitest::Test
    # 8 tiles across and 4 down
    IMAGES = { "Graphics/Tilesets/Town.png" => [256, 128] }.freeze
    TOWN = "Town.png".freeze

    def run(...)
        GraphicsFolder.with(IMAGES.transform_keys { |name| name.delete_suffix(".png") }) { super }
    end

    def setup
        @tilesets = TilemapRenderer::TilesetBitmaps.new
        @tilesets.add(TOWN)
    end

    def test_hold_loaded_reuses_a_tileset_removed_and_added_again
        town = @tilesets[TOWN]

        @tilesets.hold_loaded do
            @tilesets.remove(TOWN)
            @tilesets.add(TOWN)
        end

        assert_same town, @tilesets[TOWN]
        refute_predicate town, :disposed?
    end

    def test_hold_loaded_lets_go_of_a_tileset_not_added_again
        @tilesets.hold_loaded { @tilesets.remove(TOWN) }

        assert_nil @tilesets[TOWN]
    end
end
