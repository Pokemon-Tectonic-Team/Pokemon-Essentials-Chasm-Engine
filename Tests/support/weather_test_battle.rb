# A real PokeBattle_Battle holding only the state the weather helpers read: the field's weather,
# whether its special effect is on, and the battlers whose abilities can suppress it.
class WeatherTestBattle < PokeBattle_Battle
    Field = Struct.new(:weather, :specialWeatherEffect)

    def initialize(weather:, special: false, battlers: []) # rubocop:disable Lint/MissingSuper -- a fake: sets only its own state, skipping the real initializer by design
        @field = Field.new(weather, special)
        @battlers = battlers
    end
end
