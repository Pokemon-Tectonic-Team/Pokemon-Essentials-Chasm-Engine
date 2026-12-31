# A TestBattle that answers pbChooseTriggeredOption with the last option, recording in asked the
# battler, the option names and the AI's default index (nil for a random pick).
class OptionTestBattle < TestBattle
    attr_reader :asked

    def pbChooseTriggeredOption(battler, options, optionNames, _prompt, ai_default_index: nil)
        @asked = [battler, optionNames, ai_default_index]
        options.last
    end
end
