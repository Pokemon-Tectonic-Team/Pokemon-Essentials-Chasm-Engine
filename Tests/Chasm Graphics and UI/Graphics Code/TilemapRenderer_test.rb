require_relative "../../support/test_helper"
require_relative "../../support/graphics_folder"

class TilesetBitmapsTest < Minitest::Test
    # 8 tiles across and 4 down
    IMAGES = { "Graphics/Tilesets/Town.png" => [256, 128] }.freeze
    TOWN = "Town.png".freeze
    FIRST_TILE = TilemapRenderer::TILESET_START_ID

    def run(...)
        GraphicsFolder.with(IMAGES.transform_keys { |name| name.delete_suffix(".png") }) { super }
    end

    def setup
        @tilesets = TilemapRenderer::TilesetBitmaps.new
        @tilesets.add(TOWN)
    end

    # Where each tile was drawn, and where in the tileset it came from
    def drawn(tile_id, width, height)
        dest = Bitmap.new(32 * width, 32 * height)
        @tilesets.draw_tiles(dest, TOWN, tile_id, width, height)
        return dest.blts.to_h { |x, y, _source, rect| [[x, y], [rect.x, rect.y]] }
    end

    def test_draw_tiles_takes_the_block_above_and_right_of_the_tile
        bottom_left = FIRST_TILE + 8 + 2 # Third tile of the second row

        assert_equal({ [0, 0] => [64, 0], [32, 0] => [96, 0], [0, 32] => [64, 32], [32, 32] => [96, 32] },
                     drawn(bottom_left, 2, 2))
    end

    def test_draw_tiles_leaves_out_what_is_past_the_tileset_s_edges
        assert_equal({ [0, 32] => [224, 0] }, drawn(FIRST_TILE + 7, 2, 2))
    end

    def test_draw_tiles_follows_a_wrapped_tileset_into_its_next_column
        # As if the 4 rows were the first of two columns: the fifth row is beside the first
        @tilesets.instance_variable_get(:@bitmap_wraps)[TOWN] = true

        assert_equal({ [0, 0] => [0, 96], [0, 32] => [256, 0] }, drawn(FIRST_TILE + (4 * 8), 1, 2))
    end

    def test_draw_tiles_draws_nothing_from_a_tileset_not_loaded
        refute @tilesets.draw_tiles(Bitmap.new(32, 32), "Cave.png", FIRST_TILE, 1, 1)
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

class TilemapRendererTest < Minitest::Test
    TOWN = TilesetBitmapsTest::TOWN

    def run(...)
        GraphicsFolder.with("Graphics/Tilesets/Town" => [256, 128]) { super }
    end

    def setup
        @renderer = TilemapRenderer.new(nil)
        @renderer.add_tileset(TOWN)
    end

    def test_hold_loaded_reuses_a_tileset_removed_and_added_again
        town = @renderer.tilesets[TOWN]

        @renderer.hold_loaded do
            @renderer.remove_tileset(TOWN)
            @renderer.add_tileset(TOWN)
        end

        assert_same town, @renderer.tilesets[TOWN]
    end

    def test_dispose_disposes_its_tiles_and_tilesets
        town = @renderer.tilesets[TOWN]
        tile = @renderer.instance_variable_get(:@tiles)[0][0][0]

        @renderer.dispose

        assert_predicate town, :disposed?
        assert_predicate tile, :disposed?
    end
end
