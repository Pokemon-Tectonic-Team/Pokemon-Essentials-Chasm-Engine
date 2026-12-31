require_relative "../support/test_helper"

# Which of a trainer's Pokémon count towards their tribes, and whether any tribe is shared.
class TribalBonusTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        GameData::Tribe.register({ id: :LOYAL, id_number: 1, threshold: 2 })
        GameData::Tribe.register({ id: :CLEVER, id_number: 2, threshold: 2 })
        GameData::Tribe.register({ id: :GONE, id_number: 3, threshold: 1, cut: true })
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0, tribes: %i[LOYAL GONE])
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0, tribes: %i[LOYAL CLEVER])
        @trainer = NPCTrainer.new("Blue", :RIVAL)
        @trainer.party = [make_pokemon(:EEVEE)]
    end

    # The counts, and the tribes giving their bonus.
    def counted
        bonus = @trainer.tribalBonus
        bonus.updateTribeCount
        [bonus.tribeCounts, bonus.tribesGivingBonus]
    end

    def test_a_trainers_party_is_counted_without_cut_tribes
        assert_equal [{ LOYAL: 1, CLEVER: 0 }, []], counted
    end

    def test_a_tribe_gives_its_bonus_at_its_threshold
        @trainer.party.push(make_pokemon(:PIDGEY))

        assert_equal [{ LOYAL: 2, CLEVER: 1 }, [:LOYAL]], counted
    end

    def test_two_pokemon_sharing_a_tribe_overlap
        alone = @trainer.tribalBonus.hasAnyTribeOverlap?
        @trainer.party.push(make_pokemon(:PIDGEY))

        assert_equal [false, true], [alone, @trainer.tribalBonus.hasAnyTribeOverlap?]
    end

    def test_a_standby_party_is_counted_instead_of_the_party
        @trainer.standby_party = [make_pokemon(:PIDGEY), make_pokemon(:PIDGEY)]

        assert_equal [{ LOYAL: 2, CLEVER: 2 }, %i[LOYAL CLEVER]], counted
    end

    def test_the_party_is_counted_again_once_the_standby_party_is_cleared
        @trainer.standby_party = [make_pokemon(:PIDGEY), make_pokemon(:PIDGEY)]
        counted
        @trainer.standby_party = nil

        assert_equal [{ LOYAL: 1, CLEVER: 0 }, []], counted
    end
end
