require_relative "../../support/test_helper"

class AIBossClassesTest < Minitest::Test
    # Takes the last element of each sample, recording the samples and what is narrated.
    class NarratingBattle
        attr_reader :samples

        def initialize = @samples = []
        def pbDisplayBossNarration(_message); end

        def pbRandomSample(array)
            @samples.push(array)
            array.last
        end
    end

    PartyMember = Struct.new(:type1, :type2)
    TrainerStub = Struct.new(:party)

    def teardown
        $Trainer = nil
    end

    # The drive isn't a recorded choice, so it is rolled again on replay, from the battle's rolls.
    def test_genesect_breaks_a_tie_between_drives_with_the_battles_rolls
        %i[ELECTRIC FIRE ICE WATER].each { |type| create_type(id: type) }
        create_type(id: :STEEL, weaknesses: %i[FIRE WATER])
        %i[SHOCKDRIVE BURNDRIVE CHILLDRIVE DOUSEDRIVE].each { |item| create_item(id: item) }
        $Trainer = TrainerStub.new([PartyMember.new(:STEEL, :STEEL)])
        user = TestBattler.new(index: 1)
        battle = NarratingBattle.new
        PokeBattle_AI_GENESECT.new(user, battle).startBattle(user, battle)

        assert_equal [[%i[BURNDRIVE DOUSEDRIVE]], [:DOUSEDRIVE]], [battle.samples, user.items]
    end
end
