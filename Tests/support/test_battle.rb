# A stand-in for PokeBattle_Battle in move and handler tests: the battlers, their chosen actions
# and the priority order are given, pbDisplay records each message instead of showing it, and
# each ability splash shown or hidden is recorded in splashes.
class TestBattle
    attr_reader :choices, :messages, :splashes

    def initialize(battlers: [], choices: [], priority: nil)
        @battlers = battlers
        @choices = choices
        @priority = priority
        @messages = []
        @splashes = []
    end

    def eachBattler(&)
        @battlers.each(&)
    end

    # As the game's: each unfainted battler on the same side (index parity) as idxBattler, which
    # may be a battler or an index.
    def eachSameSideBattler(idxBattler = 0)
        idxBattler = idxBattler.index if idxBattler.respond_to?(:index)
        @battlers.each { |b| yield b if b && !b.fainted? && (b.index & 1) == (idxBattler & 1) }
    end

    # The priority order given, or the battlers in the order given when none was.
    def pbPriority
        @priority || @battlers
    end

    def pbDisplay(message)
        @messages << message
    end

    # Records [:show, battler, ability].
    def pbShowAbilitySplash(battler, ability, _delay = false)
        @splashes << [:show, battler, ability]
    end

    # Records [:hide, battler].
    def pbHideAbilitySplash(battler)
        @splashes << [:hide, battler]
    end
end
