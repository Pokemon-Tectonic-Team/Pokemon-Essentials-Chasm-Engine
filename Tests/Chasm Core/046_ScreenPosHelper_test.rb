require_relative "../support/test_helper"
require_relative "../support/graphics_folder"

class ScreenPosHelperTest < Minitest::Test
    # A character stand-in recording the height pbScreenZ passes to screen_z
    class Character
        attr_accessor :tile_id, :character_name, :screen_x, :screen_y
        attr_reader :z_heights

        def initialize(tile_id: 0, character_name: "")
            @tile_id = tile_id
            @character_name = character_name
            @screen_x = 11
            @screen_y = 22
            @z_heights = []
        end

        def screen_z(height)
            @z_heights.push(height)
            return height * 2
        end
    end

    def teardown
        ScreenPosHelper.instance_variable_get(:@heightcache).clear
    end

    def test_the_zoom_is_the_tile_size_over_32
        assert_equal [Game_Map::TILE_WIDTH / 32.0, Game_Map::TILE_HEIGHT / 32.0],
                     [ScreenPosHelper.pbScreenZoomX(nil), ScreenPosHelper.pbScreenZoomY(nil)]
    end

    def test_screen_x_and_y_come_from_the_character
        character = Character.new

        assert_equal [11, 22], [ScreenPosHelper.pbScreenX(character), ScreenPosHelper.pbScreenY(character)]
    end

    def test_a_tile_character_is_32_high
        character = Character.new(tile_id: 5)

        assert_equal 64, ScreenPosHelper.pbScreenZ(character)
        assert_equal [32], character.z_heights
    end

    def test_a_blank_character_is_zero_high
        character = Character.new

        assert_equal 0, ScreenPosHelper.pbScreenZ(character)
    end

    def test_a_graphic_character_is_a_quarter_of_its_bitmap_height
        character = Character.new(character_name: "Val")

        GraphicsFolder.with("Graphics/Characters/Val" => [64, 128]) do
            assert_equal 64, ScreenPosHelper.pbScreenZ(character)
        end
    end

    def test_an_explicit_height_overrides_the_character
        character = Character.new(tile_id: 5)

        assert_equal 20, ScreenPosHelper.pbScreenZ(character, 10)
    end

    def test_bm_height_caches_the_bitmap_height
        GraphicsFolder.with("Graphics/Characters/Val" => [64, 128]) do
            first = ScreenPosHelper.bmHeight("Val")

            AnimatedBitmap.stub(:new, ->(*) { flunk("read the bitmap again") }) do
                assert_equal first, ScreenPosHelper.bmHeight("Val")
            end
        end
    end
end
