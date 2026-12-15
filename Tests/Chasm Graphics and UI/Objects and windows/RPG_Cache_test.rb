require_relative "../../support/test_helper"
require_relative "../../support/graphics_folder"

# RPG::Cache counts the users of each image, and disposes it once the last one does.
class RPGCacheTest < Minitest::Test
    IMAGES = { "Graphics/Pictures/Orb" => [64, 64], "Graphics/Pictures/Gem" => [64, 64] }.freeze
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
end
