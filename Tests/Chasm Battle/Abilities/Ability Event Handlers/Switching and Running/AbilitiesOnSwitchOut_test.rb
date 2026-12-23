require_relative "../../../../support/test_helper"

# CLUMSYKINESIS dropping an item and COSTUMECHANGE changing Oricorio's form.
class AbilitiesOnSwitchOutTest < Minitest::Test
    class OricorioBattler < TestBattler
        attr_reader :new_form

        def species = :ORICORIO
        def pbChangeForm(form, _message) = @new_form = form
    end

    def setup
        @battle = OptionTestBattle.new
    end

    def trigger(ability, battler)
        BattleHandlers.triggerAbilityOnSwitchOut(ability, battler, @battle, false)
    end

    def test_clumsy_kinesis_drops_the_item_picked_of_those_it_can_lose
        %i[ORANBERRY LEFTOVERS MAIL].each { |item| create_item(id: item) }
        battler = TestBattler.new(items: %i[ORANBERRY LEFTOVERS MAIL], unlosable_items: [:MAIL])
        trigger(:CLUMSYKINESIS, battler)

        assert_equal [battler, %w[Oranberry Leftovers], 0], @battle.asked
        assert_equal %i[ORANBERRY MAIL], battler.items
    end

    def test_clumsy_kinesis_does_nothing_without_an_item_to_lose
        trigger(:CLUMSYKINESIS, TestBattler.new(items: [:MAIL], unlosable_items: [:MAIL]))

        assert_nil @battle.asked
        assert_empty @battle.splashes
    end

    def test_costume_change_offers_all_four_forms
        create_species(id: :ORICORIO, form_name: "A")
        %w[B C D].each.with_index(1) do |name, form|
            create_species(id: :"ORICORIO_#{form}", species: :ORICORIO, form: form, form_name: name)
        end
        battler = OricorioBattler.new
        trigger(:COSTUMECHANGE, battler)

        assert_equal [battler, %w[A B C D], 0], @battle.asked
        assert_equal 3, battler.new_form
    end
end
