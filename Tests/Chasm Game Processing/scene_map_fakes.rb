# Stand-ins for the map globals Scene_Map drives, each recording what it was asked to do.
module SceneMapFakes
    # For each test's teardown, as the per-test reset doesn't clear globals
    def self.clear_globals
        $game_map = $game_temp = $game_system = $game_player = $game_screen = $game_switches = nil
        $MapFactory = $PokemonGlobal = $PokemonTemp = $Trainer = $scene = nil
    end

    class Map
        attr_reader :map_id, :updates

        def initialize(map_id)
            @map_id = map_id
            @updates = 0
        end

        def update = @updates += 1
    end

    TerrainTagAt = Struct.new(:id)

    # $game_map, which a test can place on a terrain tag
    class GameMap < Map
        attr_accessor :terrain_id
        attr_reader :autoplays, :screen

        def initialize(map_id, screen = nil)
            super(map_id)
            @terrain_id = 0
            @autoplays = 0
            @screen = screen
        end

        def terrain_tag(_x, _y) = TerrainTagAt.new(@terrain_id)
        def autoplay = @autoplays += 1
    end

    class MapFactory
        attr_reader :maps, :setups, :scenes_started, :scene_updates

        def initialize(maps)
            @maps = maps
            @setups = []
            @scenes_started = []
            @scene_updates = 0
        end

        def hasMap?(id) = @maps.any? { |map| map.map_id == id }
        def setSceneStarted(scene) = @scenes_started.push(scene)
        def updateMaps(_scene) = @scene_updates += 1
        def setup(id) = @setups.push(id)
    end

    # A map's spriteset, or the global one with its player sprite
    class Spriteset
        attr_reader :map, :updates, :forced, :playersprite

        def initialize(map = nil)
            @map = map
            @updates = 0
            @forced = 0
            @disposed = false
            @playersprite = PlayerSprite.new
        end

        def update = @updates += 1
        def force_update_characters = @forced += 1
        def dispose = @disposed = true
        def disposed? = @disposed
    end

    class PlayerSprite
        attr_reader :shadows_cleared

        def clearShadows = @shadows_cleared = true
    end

    # The map's TilemapRenderer
    class Renderer
        attr_reader :refreshes, :updates

        def initialize
            @refreshes = 0
            @updates = 0
        end

        def disposed? = false
        def refresh = @refreshes += 1
        def update = @updates += 1
        def hold_loaded = yield
    end

    Temp = Struct.new(
        :transfer_loaded_in, :player_transferring, :player_new_map_id, :player_new_x, :player_new_y,
        :player_new_direction, :transition_processing, :transition_name, :message_window_showing, :to_title,
        :menu_calling, :menu_beep, :debug_calling, :save_calling, :in_menu,
        keyword_init: true
    )

    Audio = Struct.new(:name)

    class System
        attr_accessor :playing_bgm, :playing_bgs, :menu_disabled
        attr_reader :updates

        def initialize(playing_bgm: nil, playing_bgs: nil)
            @playing_bgm = playing_bgm
            @playing_bgs = playing_bgs
            @updates = 0
        end

        def update = @updates += 1
    end

    class Screen
        attr_reader :updates

        def initialize = @updates = 0
        def update = @updates += 1
    end

    class Player
        attr_accessor :x, :y, :move_speed, :moving
        attr_reader :turns, :updates

        def initialize
            @x = 0
            @y = 0
            @move_speed = 3
            @moving = false
            @turns = []
            @updates = 0
        end

        def moveto(x, y)
            @x = x
            @y = y
        end

        def turn_down = @turns.push(:down)
        def turn_left = @turns.push(:left)
        def turn_right = @turns.push(:right)
        def turn_up = @turns.push(:up)
        def straighten; end
        def update = @updates += 1
        def moving? = @moving
        def lock? = false
    end

    # $PokemonGlobal: the followers' events, by index
    class Global
        attr_accessor :surfing, :follower_toggled
        attr_reader :dependentEvents

        def initialize(dependentEvents = [])
            @dependentEvents = dependentEvents
            @surfing = false
            @follower_toggled = false
        end

        def addNewFrameCount; end
    end

    # $PokemonTemp, with its followers' live events
    class PokemonTemp
        attr_accessor :miniupdate, :bicycleCalling, :keyItemCalling, :hiddenMoveEventCalling
        attr_reader :dependentEvents

        def initialize(events = [])
            @dependentEvents = DependentEvents.new(events)
        end
    end

    class DependentEvents
        attr_reader :realEvents, :follows

        def initialize(realEvents)
            @realEvents = realEvents
            @follows = []
        end

        def updateDependentEvents; end
        def refresh_sprite(_animate); end
        def pbFollowEventAcrossMaps(leader, event, _instant, leaderIsTrueLeader) = @follows.push([leader, event, leaderIsTrueLeader])
    end

    FollowerEvent = Struct.new(:move_speed, :move_route_forcing)

    Interpreter = Struct.new(:updates) do
        def update = self.updates = (updates || 0) + 1
    end
end
