require_relative "../../support/test_helper"

# Trainer#to_record and Trainer.from_record: an NPC trainer's battle state as plain data.
# (TrainerTest covers GameData::Trainer.)
class TrainerRecordTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_ability(id: :RUNAWAY)
        create_item(id: :POTION)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, abilities: [:RUNAWAY], happiness: 0)
    end

    def rival
        trainer = NPCTrainer.new("Blue", :RIVAL, "Blue2")
        trainer.trainer_type_label = "Rival"
        trainer.id = 4321
        trainer.party = [make_pokemon(:EEVEE, level: 20), make_pokemon(:PIDGEY, level: 18)]
        trainer.items = [:POTION]
        trainer.lose_text = "Smell ya later"
        trainer.flags = ["HideClass"]
        trainer.policies = [:CHEATER]
        trainer.policyStates = { switched: 1 }
        trainer
    end

    def test_an_npc_trainer_round_trips_through_its_record
        record = rival.to_record

        assert_equal record, Trainer.from_record(record).to_record
    end

    def test_a_loaded_npc_trainer_keeps_its_state
        loaded = Trainer.from_record(rival.to_record)

        assert_attributes({ class: NPCTrainer, name: "Blue", name_for_hashing: "Blue2", trainer_type: :RIVAL, id: 4321,
                            items: [:POTION], lose_text: "Smell ya later", flags: ["HideClass"], policies: [:CHEATER], }, loaded)
    end

    def test_a_loaded_trainer_keeps_its_party
        loaded = Trainer.from_record(rival.to_record)

        assert_equal([[:EEVEE, 20], [:PIDGEY, 18]], loaded.party.map { |pkmn| [pkmn.species, pkmn.level] })
    end

    def test_a_trainer_with_no_standby_party_loads_with_none
        assert_nil Trainer.from_record(rival.to_record).standby_party
    end

    def test_a_standby_party_round_trips
        trainer = rival
        trainer.standby_party = [make_pokemon(:PIDGEY, level: 9)]
        loaded = Trainer.from_record(trainer.to_record)

        assert_equal([[:PIDGEY, 9]], loaded.standby_party.map { |pkmn| [pkmn.species, pkmn.level] })
    end

    # The tribal bonus counts the trainer's party, so it is built again for the loaded one.
    def test_a_loaded_trainer_has_its_own_tribal_bonus
        loaded = Trainer.from_record(rival.to_record)

        assert_same loaded, loaded.tribalBonus.trainer
    end

    def test_editing_a_record_leaves_its_trainer_alone
        trainer = rival
        trainer.to_record[:flags].push("NoPerfect")

        assert_equal ["HideClass"], trainer.flags
    end

    # An online partner's win text is set after the trainer is made, and ends the replay too.
    def test_a_loaded_trainer_keeps_its_win_text
        trainer = rival
        trainer.win_text = +"Too easy"

        assert_equal "Too easy", Trainer.from_record(trainer.to_record).win_text
    end
end

# A trainer's party queries, which skip empty slots.
class TrainerPartyTest < Minitest::Test
    include RulesHelpers

    def setup
        create_type(id: :NORMAL)
        create_type(id: :FLYING)
        create_ability(id: :RUNAWAY)
        create_species(id: :EEVEE, abilities: [:RUNAWAY], happiness: 0)
        create_species(id: :PIDGEY, type1: :FLYING, abilities: [:RUNAWAY], happiness: 0)
    end

    # Eevee, an empty slot, then a fainted Pidgey. Each has an owner, as the default one's name is
    # a literal that deep_clone would write to.
    def trainer
        trainer = NPCTrainer.new("Blue", :RIVAL)
        trainer.party = [make_pokemon(:EEVEE, level: 20), nil, make_pokemon(:PIDGEY, level: 18)]
        trainer.party.compact.each { |pokemon| pokemon.owner = Pokemon::Owner.new(1, +"Blue", 0, 0) }
        trainer.party[2].hp = 0
        trainer
    end

    def test_only_able_pokemon_are_counted_and_last
        blue = trainer

        assert_equal [1, :EEVEE], [blue.able_pokemon_count, blue.last_able_pokemon.species]
        assert_equal [:PIDGEY, :PIDGEY], [blue.last_party.species, blue.last_pokemon.species]
    end

    def test_an_empty_party_has_no_last_pokemon
        blue = NPCTrainer.new("Blue", :RIVAL)

        assert_equal [nil, nil, nil], [blue.last_party, blue.last_pokemon, blue.last_able_pokemon]
    end

    def test_a_fainted_pokemon_still_counts_for_its_species_but_only_in_its_form
        blue = trainer

        assert_equal [true, false], [blue.has_species?(:PIDGEY), blue.has_species?(:PIDGEY, 1)]
    end

    # Fateful encounters are obtain method 4.
    def test_only_a_fatefully_met_pokemon_is_fateful
        blue = trainer
        before = blue.has_fateful_species?(:EEVEE)
        blue.party[0].obtain_method = 4

        assert_equal [false, true], [before, blue.has_fateful_species?(:EEVEE)]
    end

    # :DARK isn't a registered type.
    def test_a_type_counts_if_any_party_member_has_it
        blue = trainer

        assert_equal [true, true, false], [blue.has_pokemon_of_type?(:NORMAL), blue.has_pokemon_of_type?(:FLYING), blue.has_pokemon_of_type?(:DARK)]
    end

    def test_healing_the_party_revives_the_fainted
        blue = trainer
        blue.party.compact!
        blue.heal_party

        assert_equal 2, blue.able_pokemon_count
    end

    def test_trainers_are_equal_by_name_and_type
        assert_equal [true, false], [trainer == NPCTrainer.new("Blue", :RIVAL), trainer == NPCTrainer.new("Blue", :LASS)]
    end

    def test_inspecting_a_trainer_shows_its_name_and_party
        blue = trainer
        blue.party.compact!
        shown = blue.stub(:full_name, "Rival Blue") { blue.inspect }

        assert_match(/ Rival Blue @party=\[:EEVEE, :PIDGEY\]>\z/, shown)
    end

    def test_a_foreign_id_is_never_the_trainers_own
        blue = trainer
        blue.id = 0
        rolls = [0, 0, 1, 0]

        assert_equal 1, blue.stub(:rand, ->(_max) { rolls.shift }) { blue.make_foreign_ID }
    end

    # What cloning reads from the player.
    ClonedPlayer = Struct.new(:name, :trainer_type, :id, :party)

    def test_a_players_clone_has_their_id_and_a_copy_of_their_party
        player = ClonedPlayer.new("Luna", :POKEMONTRAINER, 1234, trainer.party.compact)
        clone = NPCTrainer.cloneFromPlayer(player, true)
        same = clone.party.zip(player.party).map { |copy, original| [copy.species, copy.equal?(original)] }

        assert_attributes({ name: "Clone of Luna", id: player.id, flags: ["HideClass"] }, clone)
        assert_equal [[:EEVEE, false], [:PIDGEY, false]], same
    end
end
