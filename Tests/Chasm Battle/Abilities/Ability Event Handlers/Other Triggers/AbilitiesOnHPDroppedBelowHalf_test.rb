require_relative "../../../../support/test_helper"

# VOIDWARRANTY changing Rotom's form.
class AbilitiesOnHPDroppedBelowHalfTest < Minitest::Test
    class RotomBattler < TestBattler
        attr_reader :new_form

        def species = :ROTOM
        def form = 1
        def pbChangeForm(form, _message) = @new_form = form
        def refreshBattleMoves = nil
    end

    def test_void_warranty_offers_every_form_but_the_current_one
        create_species(id: :ROTOM, form_name: "Plain")
        create_species(id: :ROTOM_1, species: :ROTOM, form: 1, form_name: "Heat")
        create_species(id: :ROTOM_2, species: :ROTOM, form: 2, form_name: "Wash")
        battle = OptionTestBattle.new
        battler = RotomBattler.new(battle: battle)
        BattleHandlers.triggerAbilityOnHPDroppedBelowHalf(:VOIDWARRANTY, battler, battle)

        assert_equal [battler, %w[Plain Wash], 0], battle.asked
        assert_equal 2, battler.new_form
    end
end
