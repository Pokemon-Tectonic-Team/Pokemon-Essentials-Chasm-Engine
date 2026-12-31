require_relative "../../support/test_helper"

class VariableTypeMoveCodesTest < Minitest::Test
    # A TestBattle whose scene picks choice_index, with choices through the live decision backend.
    class ChoiceBattle < TestBattle
        attr_reader :scene, :decision_sync, :autoTesting

        Scene = Struct.new(:choice_index) do
            def pbChooseWithThinkingLoop(_prompt, _options) = choice_index
        end

        def initialize(choice_index: 0, **keywords)
            super(**keywords)
            @scene = Scene.new(choice_index)
            @decision_sync = BattleDecisionSync::LiveBackend.new
            @autoTesting = false
        end
    end

    # A player's Genesect that records its form changes.
    class GenesectBattler < TestBattler
        attr_reader :form, :form_changes

        def initialize(**keywords)
            super(abilities: [:MODUSSWITCH], **keywords)
            @form = 0
            @form_changes = []
        end

        def countsAs?(speciesCheck) = speciesCheck == :GENESECT
        def pbOwnedByPlayer? = true
        def pbChangeForm(newForm, _msg) = @form_changes.push(newForm)
    end

    def setup
        %i[SHOCKDRIVE BURNDRIVE CHILLDRIVE DOUSEDRIVE].each { |drive| create_item(id: drive) }
    end

    # Techno Blast's chosen drive and the forms the user changed to.
    def techno_blast_choice(replayed_choice, choice_index: 0)
        battle = ChoiceBattle.new(choice_index: choice_index)
        user = GenesectBattler.new
        move = make_move(PokeBattle_Move_TechnoBlast, battle: battle, id: :TECHNOBLAST)
        [move.resolutionChoice(user, replayed_choice), user.form_changes]
    end

    def test_techno_blast_returns_the_drive_the_player_picks
        assert_equal [:CHILLDRIVE, [3]], techno_blast_choice(nil, choice_index: 2)
    end

    def test_techno_blast_loads_a_replayed_drive
        assert_equal [:BURNDRIVE, [2]], techno_blast_choice(:BURNDRIVE)
    end

    def test_techno_blast_reveals_every_drive_to_the_ai
        user = TestBattler.new
        make_move(PokeBattle_Move_TechnoBlast, id: :TECHNOBLAST).pbEffectAfterAllHits(user, nil)

        assert_equal %i[SHOCKDRIVE BURNDRIVE CHILLDRIVE DOUSEDRIVE], user.learned_items
    end

    # Each move takes its chosen type only while holding its own item.
    def test_multi_attack_and_judgment_need_their_own_item_for_the_chosen_type
        chosen = Struct.new(:itemTypeChosen).new(:FIRE)
        multiAttack, judgment = %i[MULTIATTACK JUDGMENT].map { |id| make_move(PokeBattle_Move_TypeDependsOnUserSpecialItem, id: id) }
        types = [[multiAttack, :MEMORYSET], [judgment, :PRISMATICPLATE], [judgment, :MEMORYSET]].map do |move, item|
            move.pbBaseType(TestBattler.new(items: [item], pokemon: chosen))
        end

        assert_equal %i[FIRE FIRE NORMAL], types
    end
end
