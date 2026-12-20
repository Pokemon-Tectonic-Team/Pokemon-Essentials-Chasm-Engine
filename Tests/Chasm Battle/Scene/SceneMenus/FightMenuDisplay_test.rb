require_relative "../../../support/test_helper"
require_relative "../../../support/graphics_folder"

class FightMenuDisplayTest < Minitest::Test
    IMAGES = {
        "Graphics/Pictures/Battle/cursor_fight" => [384, 92],
        "Graphics/Pictures/types" => [64, 28],
        "Graphics/Pictures/Battle/cursor_mega" => [64, 64],
        "Graphics/Pictures/Battle/cursor_shift" => [64, 64],
        "Graphics/Pictures/move_info_display_3x3" => [512, 160],
        "Graphics/Pictures/Battle/pp_usage_up" => [32, 32],
        "Graphics/Pictures/Battle/cursor_fight_shade" => [152, 30],
        "Graphics/Pictures/Battle/overlay_fight" => [512, 96],
        "Graphics/Pictures/Battle/cursor_fight_highlight" => [5624, 30],
    }.freeze

    def run(...)
        GraphicsFolder.with(IMAGES) { super }
    end

    def test_dispose_disposes_every_graphic_it_loaded
        menu = FightMenuDisplay.new(Viewport.new(0, 0, Graphics.width, Graphics.height), 100)
        names = %i[@buttonBitmap @typeBitmap @megaEvoBitmap @shiftBitmap @moveInfoDisplayBitmap @ppUsageUpBitmap @cursorShadeBitmap]
        graphics = names.map { |name| menu.instance_variable_get(name) }

        menu.dispose

        assert(graphics.all?(&:disposed?))
    end
end

# Each foe's predictor shows how effective the chosen move is against it
class FightMenuMoveOutcomeTest < Minitest::Test
    # Stands in for a move: how effective it is was worked out already
    class FakeMove
        def initialize(effectiveness) = @effectiveness = effectiveness
        def pbCalcTypes(_user) = [:FIRE]
        def pbCalcTypeMod(_types, _user, _target, _forDisplay) = @effectiveness
        def baseDamage = 80
    end

    # A move that deals the same damage however effective it is
    class FakeFixedDamageMove < PokeBattle_FixedDamageMove
        def initialize(effectiveness) = @effectiveness = effectiveness # rubocop:disable Lint/MissingSuper -- the fake needs none of a real move's state
        def pbCalcTypes(_user) = [:FIRE]
        def pbCalcTypeMod(_types, _user, _target, _forDisplay) = @effectiveness
        def baseDamage = 80
    end

    class FakePredictor
        attr_accessor :basePower
        attr_reader :effectiveness

        def setEffectiveness(text, color) = @effectiveness = [text, color]
    end

    FakeFoe = Struct.new(:moveOutcomePredictor)

    def outcome(move)
        foe = FakeFoe.new(FakePredictor.new)
        FightMenuDisplay.allocate.setMoveOutcomePredictor(move, foe)
        text, color = foe.moveOutcomePredictor.effectiveness
        return [text, EFFECTIVENESS_COLORS.index(color)]
    end

    def test_each_effectiveness_has_its_own_label_and_colour
        outcomes = [0, 0.25, 0.5, 1, 2, 4].map { |effectiveness| outcome(FakeMove.new(effectiveness)) }

        assert_equal [["No Effect", 0], ["Barely", 1], ["Not Very", 2], ["Neutral", 3], ["Super", 4], ["Hyper", 5]], outcomes
    end

    # As with an avatar's diluted effectiveness
    def test_an_effectiveness_between_the_usual_ones_takes_the_label_below_it
        outcomes = [0.75, 1.5, 3].map { |effectiveness| outcome(FakeMove.new(effectiveness)).first }

        assert_equal %w[Not\ Very Super Hyper], outcomes
    end

    def test_a_fixed_damage_move_is_neutral_unless_it_has_no_effect
        outcomes = [0, 0.5, 2].map { |effectiveness| outcome(FakeFixedDamageMove.new(effectiveness)).first }

        assert_equal ["No Effect", "Neutral", "Neutral"], outcomes
    end
end
