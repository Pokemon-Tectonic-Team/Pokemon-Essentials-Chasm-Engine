require_relative "../../support/test_helper"

# Trainer#to_record and Trainer.from_record: an NPC trainer's battle state as plain data, for VS
# Recorder. (TrainerTest covers GameData::Trainer.)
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
end
