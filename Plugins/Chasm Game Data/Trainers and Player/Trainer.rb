#===============================================================================
# Basic trainer class (use a child class rather than this one)
#===============================================================================
class Trainer
    attr_accessor :trainer_type
    attr_accessor :trainer_type_label
    attr_accessor :name
    attr_accessor :id
    attr_accessor :language
    attr_accessor :party
    # Optional override of the roster Tribe membership is counted against (TribalBonus#updateTribeCount).
    # Lets an online battle where only some of a trainer's brought Pokemon are actually fighting (e.g. Pick 4
    # formats) still count tribes against everyone they brought, not just whoever's in the battle itself.
    # nil except on the two trainers of an online battle (set by PokeBattle_CableClub#initialize).
    attr_accessor :standby_party
    attr_reader   :name_for_hashing
    attr_accessor :policies
    attr_accessor :tribalBonus

    def inspect
        str = super.chop
        party_str = @party.map { |p| p.species_data.species }.inspect
        str << format(" %<name>s @party=%<party>s>", name: full_name, party: party_str)
        return str
    end

    def full_name
        return _INTL("{1} {2}", trainer_type_name, @name)
    end

    # avoid problematic characters for online communication
    def safe_name
        if !stringIsUnsafe(@name)
            return @name
        end
        return "Val"
    end

    #=============================================================================

    # Portion of the ID which is visible on the Trainer Card
    def public_ID(id = nil)
        return id ? id & 0xFFFF : @id & 0xFFFF
    end

    # Other portion of the ID
    def secret_ID(id = nil)
        return id ? id >> 16 : @id >> 16
    end

    # Random ID other than this Trainer's ID
    def make_foreign_ID
        loop do
            ret = rand(2**16) | (rand(2**16) << 16)
            return ret if ret != @id
        end
        return 0
    end

    #=============================================================================

    # Used for battled trainers, so cable_club_name is appropriate here and won't interfere with character creation.
    def trainer_type_name
        tr_type = GameData::TrainerType.get(@trainer_type_label || @trainer_type)
        return tr_type.cable_club_name || tr_type.name
    end

    def base_money; return GameData::TrainerType.get(@trainer_type).base_money; end
    def gender; return GameData::TrainerType.get(@trainer_type).gender; end
    def male?; return GameData::TrainerType.get(@trainer_type).male?; end
    def female?; return GameData::TrainerType.get(@trainer_type).female?; end
    def skill_level; return GameData::TrainerType.get(@trainer_type).skill_level; end
    def skill_code; return GameData::TrainerType.get(@trainer_type).skill_code; end

    def wild?; return GameData::TrainerType.get(@trainer_type).wild?; end

    def has_skill_code?(code)
        c = skill_code
        return c && c != "" && c[/#{code}/]
    end

    #=============================================================================

    def pokemon_party
        return @party.find_all { |p| p && !p.egg? }
    end

    def able_party
        return @party.find_all { |p| p && !p.egg? && p.able? }
    end

    def party_count
        return @party.length
    end

    def pokemon_count
        ret = 0
        @party.each { |p| ret += 1 if p && !p.egg? }
        return ret
    end

    def able_pokemon_count
        ret = 0
        @party.each { |p| ret += 1 if p&.able? }
        return ret
    end

    # Counts party members that are alive (HP > 0, not afraid, not egg),
    # regardless of ability-based restrictions like PACIFIST or UnableByDefault.
    def alive_pokemon_count
        ret = 0
        @party.each { |p| ret += 1 if p && !p.fainted? }
        return ret
    end

    def party_full?
        return party_count >= Settings::MAX_PARTY_SIZE
    end

    # Returns true if there are no usable Pokémon in the player's party.
    def all_fainted?
        return able_pokemon_count == 0
    end

    def first_party
        return @party[0]
    end

    def first_pokemon
        return pokemon_party[0]
    end

    def first_able_pokemon
        return able_party[0]
    end

    def last_party
        return @party.empty? ? nil : @party[-1]
    end

    def last_pokemon
        p = pokemon_party
        return p.empty? ? nil : p[-1]
    end

    def last_able_pokemon
        p = able_party
        return p.empty? ? nil : p[-1]
    end

    def remove_pokemon_at_index(index)
        return false if index < 0 || index >= party_count
        have_able = false
        @party.each_with_index do |pkmn, i|
            have_able = true if i != index && pkmn.able?
            break if have_able
        end
        return false if !have_able
        @party.delete_at(index)
        return true
    end

    # Returns the pokemon at that index in the party
    # Or the last party member if the first candidate has Illusion
    def displayPokemonAtIndex(index)
        pokemonToDisplay = @party[index]
        if pokemonToDisplay.hasAbility?(%i[ILLUSION INCOGNITO])
            pokemonToDisplay = @party.last
        end
        return pokemonToDisplay
    end

    # Checks whether the trainer would still have an unfainted Pokémon if the
    # Pokémon given by _index_ were removed from the party.
    def has_other_able_pokemon?(index)
        @party.each_with_index { |pkmn, i| return true if i != index && pkmn.able? }
        return false
    end

    # Returns true if there is a Pokémon of the given species in the trainer's
    # party. You may also specify a particular form it should be.
    def has_species?(species, form = -1)
        return pokemon_party.any? { |p| p&.isSpecies?(species) && (form < 0 || p.form == form) }
    end

    # Returns whether there is a fatefully met Pokémon of the given species in the
    # trainer's party.
    def has_fateful_species?(species)
        return pokemon_party.any? { |p| p&.isSpecies?(species) && p.obtain_method == 4 }
    end

    # Returns whether there is a Pokémon with the given type in the trainer's
    # party.
    def has_pokemon_of_type?(type)
        return false if !GameData::Type.exists?(type)
        type = GameData::Type.get(type).id
        return pokemon_party.any? { |p| p&.hasType?(type) }
    end

    # Checks whether any Pokémon in the party knows the given move, and returns
    # the first Pokémon it finds with that move, or nil if no Pokémon has that move.
    def get_pokemon_with_move(move)
        pokemon_party.each { |pkmn| return pkmn if pkmn.hasMove?(move) }
        return nil
    end

    # Fully heal all Pokémon in the party.
    def heal_party
        @party.each(&:heal)
    end

    #=============================================================================

    def initialize(name, trainer_type)
        @trainer_type = trainer_type
        @name         = name
        @id           = rand(2**16) | (rand(2**16) << 16)
        @language     = pbGetLanguage
        @party        = []
        @policies = []
        @tribalBonus = TribalBonus.new(self)
    end

    def ==(other)
        name == other.name &&
            trainer_type == other.trainer_type
    end

    #=============================================================================
    # Plain-data records
    #=============================================================================

    # @return [Hash] the state battles read from this trainer, as plain data (see Trainer.from_record)
    def to_record
        return {
          :player             => false,
          :trainer_type       => @trainer_type,
          :trainer_type_label => @trainer_type_label,
          :name               => @name.clone,
          :id                 => @id,
          :language           => @language,
          :party              => @party.map { |pkmn| pkmn&.to_record },
          :standby_party      => @standby_party&.map { |pkmn| pkmn&.to_record },
          :policies           => @policies.clone,
        }
    end

    # @param record [Hash] a record made by #to_record
    # @return [Player, NPCTrainer] the loaded trainer
    def self.from_record(record)
        if record[:player]
            trainer = Player.new(record[:name].clone, record[:trainer_type])
        else
            trainer = NPCTrainer.new(record[:name].clone, record[:trainer_type], record[:name_for_hashing]&.clone)
        end
        trainer.load_record(record)
        trainer.tribalBonus = TribalBonus.new(trainer)
        return trainer
    end

    def load_record(record)
        @trainer_type_label = record[:trainer_type_label]
        @id                 = record[:id]
        @language           = record[:language]
        @party              = record[:party].map { |pkmn| pkmn && Pokemon.from_record(pkmn) }
        @standby_party      = record[:standby_party]&.map { |pkmn| pkmn && Pokemon.from_record(pkmn) }
        @policies           = record[:policies].clone
    end
end

#===============================================================================
# Trainer class for NPC trainers
#===============================================================================
class NPCTrainer < Trainer
    attr_accessor :items
    attr_accessor :lose_text
    attr_accessor :policyStates
    attr_accessor :flags
    attr_reader   :name_for_hashing

    def initialize(name, trainer_type, name_for_hashing = nil)
        super(name, trainer_type)
        @items     = []
        @lose_text = nil
        @policyStates = {}
        @name_for_hashing = name_for_hashing || name
        @flags = []
    end

    def full_name
        return _INTL("Mysterious Trainer") if is_hide_name?
        return @name if is_hide_trainer_class?
        return super
    end

    def is_no_perfect?
        return @flags.include?("NoPerfect")
    end

    def is_hide_name?
        return @flags.include?("HideIdentity")
    end

    def is_hide_trainer_class?
        return @flags.include?("HideClass")
    end

    def to_record
        return super.merge({
          :items            => @items.clone,
          :lose_text        => @lose_text&.clone,
          :win_text         => @win_text&.clone,
          :policyStates     => @policyStates.clone,
          :flags            => @flags.clone,
          :name_for_hashing => @name_for_hashing&.clone,
        })
    end

    def load_record(record)
        super
        @items        = record[:items].clone
        @lose_text    = record[:lose_text]&.clone
        @win_text     = record[:win_text]&.clone
        @policyStates = record[:policyStates].clone
        @flags        = record[:flags].clone
    end

    def self.cloneFromPlayer(playerObject, _deepClone)
        trainerClone = NPCTrainer.new("Clone of #{playerObject.name}", playerObject.trainer_type)
        trainerClone.id = playerObject.id
        trainerClone.flags.push("HideClass")

        playerObject.party.each do |partyMember|
            trainerClone.party.push(partyMember.deep_clone)
        end

        return trainerClone
    end
end

class Object
    def deep_clone
        return @deep_cloning_obj if @deep_cloning
        @deep_cloning_obj = clone
        @deep_cloning_obj.instance_variables.each do |var|
            val = @deep_cloning_obj.instance_variable_get(var)
            begin
                @deep_cloning = true
                val = val.deep_clone
            rescue TypeError, RuntimeError
                next
            ensure
                @deep_cloning = false
            end
            @deep_cloning_obj.instance_variable_set(var, val)
        end
        deep_cloning_obj = @deep_cloning_obj
        @deep_cloning_obj = nil
        deep_cloning_obj
    end
end
