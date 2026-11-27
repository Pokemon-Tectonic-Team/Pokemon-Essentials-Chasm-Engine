require "stringio"

# Raised when a team code doesn't match the binary layout this decoder expects
# (e.g. a Team Builder website sharing code, which uses a different, shorter format
# meant only for importing into the website, not the game). Its message is for the console.
class TeamCodeFormatError < StandardError; end

# Raised when a team code has the right layout but holds something this game can't load,
# such as an id that names nothing or a level out of range. Its message is shown to the player.
class TeamCodeDataError < StandardError; end

# Bytes required enum
module BytesRequired
    U8 = 1
    U16 = 2
    U32 = 4
end

POKE_PARTY_FORMAT_VERSION = 1
VERSION_BYTES = 4

# Byte protocol shift
ENCODING_SHIFT = 5 # The first 5 bits are reserved (unused in the new format, they represent the major version in the old one)
VERSION_MAJOR_SHIFT = 0
VERSION_MINOR_SHIFT = 5
VERSION_PATCH_SHIFT = 10
VERSION_DEV_SHIFT = 15 # End of header - u16
STYLE_HP_SHIFT = 0
STYLE_ATK_SHIFT = 5
STYLE_DEF_SHIFT = 10
STYLE_SDEF_SHIFT = 15
STYLE_SPEED_SHIFT = 20
LEVEL_SHIFT = 25 # Stats and level fit into one u32

# Byte protocol masks
ENCODING_MASK = 0xe0
VERSION_DEV_MASK = 0b1 << VERSION_DEV_SHIFT
STYLE_HP_MASK = 0b11111 << STYLE_HP_SHIFT
STYLE_ATK_MASK = 0b11111 << STYLE_ATK_SHIFT
STYLE_DEF_MASK = 0b11111 << STYLE_DEF_SHIFT
STYLE_SDEF_MASK = 0b11111 << STYLE_SDEF_SHIFT
STYLE_SPEED_MASK = 0b11111 << STYLE_SPEED_SHIFT
LEVEL_MASK = 0b1111111 << LEVEL_SHIFT

def load_team_code
    code = encode_team($Trainer.party)
    domain = Settings::DEV_VERSION ? "tectonic-dev" : "tectonic"
    System.launch("https://#{domain}.alphakretin.com/teambuilder?team=#{code}")
    pbMessage(_INTL("Pokémon team opened in team builder website."))
end

# Encodes the string id as (num chars (u8)) (u8 value 1, 2, 3...)
def encode_string_id(id, u8s)
    id_str = id.to_s
    u8s.push(id_str.length)
    id_str.each_byte { |byte| u8s.push(byte) }
end

# Encodes style points and level into a u32
def encode_stats(mon)
    sp = mon.ev
    stats = 0
    stats |= (sp[:HP] << STYLE_HP_SHIFT) & STYLE_HP_MASK
    stats |= (sp[:ATTACK] << STYLE_ATK_SHIFT) & STYLE_ATK_MASK
    stats |= (sp[:DEFENSE] << STYLE_DEF_SHIFT) & STYLE_DEF_MASK
    stats |= (sp[:SPECIAL_DEFENSE] << STYLE_SDEF_SHIFT) & STYLE_SDEF_MASK
    stats |= (sp[:SPEED] << STYLE_SPEED_SHIFT) & STYLE_SPEED_MASK
    stats |= (mon.level << LEVEL_SHIFT) & LEVEL_MASK
    return stats
end

# This game's version as a team code header's u16: major, minor and patch, plus the dev flag
def team_code_game_version
    version_split = Settings::GAME_VERSION.split(".")
    version_u16 = Settings::DEV_VERSION ? VERSION_DEV_MASK : 0
    version_u16 |= (version_split[0].to_i & 0x1f) << VERSION_MAJOR_SHIFT
    version_u16 |= (version_split[1].to_i & 0x1f) << VERSION_MINOR_SHIFT
    version_u16 |= (version_split[2].to_i & 0x1f) << VERSION_PATCH_SHIFT
    return version_u16
end

# A team code header's version u16 as text, such as "3.1.0" or "3.1.0 (dev)"
def format_team_code_game_version(version_u16)
    numbers = [VERSION_MAJOR_SHIFT, VERSION_MINOR_SHIFT, VERSION_PATCH_SHIFT].map { |shift| (version_u16 >> shift) & 0x1f }
    text = numbers.join(".")
    text += " (dev)" if version_u16.anybits?(VERSION_DEV_MASK)
    return text
end

def encode_team(party)
    buffer = StringIO.new

    # Header
    poke_party_encoding_u8 = 0 # Encoding is always 0 in this context
    poke_party_version_u8 = POKE_PARTY_FORMAT_VERSION

    data = [
        [poke_party_version_u8, BytesRequired::U8],
        [poke_party_encoding_u8, BytesRequired::U8],
        [team_code_game_version, BytesRequired::U16]
    ]

    party.each do |mon|
        next if mon.nil?

        has_1_item = mon.items.length >= 1 && !mon.items[0].nil?
        has_2_items = mon.items.length == 2 && !mon.items[1].nil?
        stats_u32 = encode_stats(mon)

        u8s = []
        encode_string_id(mon.species, u8s)
        encode_string_id(GameData::Ability.get(mon.ability).id, u8s)
        encode_string_id(has_1_item ? mon.items[0] : "", u8s)
        encode_string_id(mon.itemTypeChosen || "", u8s)
        encode_string_id(has_2_items ? mon.items[1] : "", u8s)
        mon.moves.each do |move|
            encode_string_id(move ? move.id : "", u8s)
        end
        # Pad moves if less than 4
        (4 - mon.moves.length).times { encode_string_id("", u8s) } if mon.moves.length < 4
        u8s.push(mon.form)

        u8s.each { |x| data.push([x, BytesRequired::U8]) }
        data.push([stats_u32, BytesRequired::U32])
    end

    # Write data to buffer
    data.each do |value, bytes_required|
        case bytes_required
        when BytesRequired::U8
            buffer.write([value].pack("C"))
        when BytesRequired::U16
            buffer.write([value].pack("n"))
        when BytesRequired::U32
            buffer.write([value].pack("N"))
        end
    end

    # Convert to URL-safe base64
    code = [buffer.string].pack("m0")
    code.gsub!("+", "-")
    code.gsub!("/", "_")
    code.gsub!("=", "")

    return code
end

# Reads exactly `length` bytes from buffer, raising TeamCodeFormatError instead of
# crashing with a NoMethodError on nil if the buffer runs out of data unexpectedly.
def read_team_code_bytes(buffer, length)
    data = buffer.read(length)
    if data.nil? || data.bytesize < length
        raise TeamCodeFormatError, "Expected #{length} byte(s) at offset #{buffer.pos}, but only #{data.nil? ? 0 : data.bytesize} were available (buffer size #{buffer.size})"
    end
    return data
end

# Decodes the string id from (num chars (u8)) (u8 value 1, 2, 3...). Returns the id, "" for none
def decode_string_id(buffer)
    num_chars = read_team_code_bytes(buffer, 1).unpack1("C")
    id = num_chars > 0 ? read_team_code_bytes(buffer, num_chars) : ""
    return id
end

# Returns the id of the data_class entry a decoded id names, or nil for an empty id.
# Raises TeamCodeDataError if the id names nothing.
def resolve_team_code_id(data_class, id)
    return nil if id.empty?
    data = data_class.try_get(id)
    raise TeamCodeDataError, unknown_team_code_id_message(data_class, id) if data.nil?
    return data.id
end

def unknown_team_code_id_message(data_class, id)
    if data_class == GameData::Species
        return _INTL("There's no Pokémon with the ID {1} in this version of the game.", id)
    elsif data_class == GameData::Ability
        return _INTL("There's no ability with the ID {1} in this version of the game.", id)
    elsif data_class == GameData::Item
        return _INTL("There's no item with the ID {1} in this version of the game.", id)
    elsif data_class == GameData::Type
        return _INTL("There's no type with the ID {1} in this version of the game.", id)
    else
        return _INTL("There's no move with the ID {1} in this version of the game.", id)
    end
end

# Decodes style points and level from a u32
def decode_stats(mon, buffer)
    stats = read_team_code_bytes(buffer, 4).unpack1("N")
    style_hp = (stats & STYLE_HP_MASK) >> STYLE_HP_SHIFT
    style_atk = (stats & STYLE_ATK_MASK) >> STYLE_ATK_SHIFT
    style_def = (stats & STYLE_DEF_MASK) >> STYLE_DEF_SHIFT
    style_sdef = (stats & STYLE_SDEF_MASK) >> STYLE_SDEF_SHIFT
    style_speed = (stats & STYLE_SPEED_MASK) >> STYLE_SPEED_SHIFT
    level = (stats & LEVEL_MASK) >> LEVEL_SHIFT
    max_level = GameData::GrowthRate.max_level
    unless level.between?(1, max_level)
        raise TeamCodeDataError, _INTL("{1} is level {2}, but levels go from 1 to {3}.", mon.name, level, max_level)
    end
    # Attack and Sp. Atk share one style value, so it counts once towards the total
    style_values = [style_hp, style_atk, style_def, style_sdef, style_speed]
    if style_values.max > STYLE_VALUE_MAX || style_values.sum > STYLE_VALUE_TOTAL
        raise TeamCodeDataError, _INTL("{1}'s style points are invalid. Each can be at most {2}, and together at most {3}.",
          mon.name, STYLE_VALUE_MAX, STYLE_VALUE_TOTAL)
    end

    mon.ev[:HP] = style_hp
    mon.ev[:ATTACK] = style_atk
    mon.ev[:DEFENSE] = style_def
    mon.ev[:SPECIAL_ATTACK] = style_atk
    mon.ev[:SPECIAL_DEFENSE] = style_sdef
    mon.ev[:SPEED] = style_speed
    mon.level = level

    # force stats to recalculate
    mon.calc_stats
end

# Returns the party a team code holds, or [] for a code too short to have a header. Raises
# TeamCodeFormatError for a code in another layout and TeamCodeDataError for one this game can't
# load. Fields that are only illegal (an ability, item, item type or move the Pokémon can't have)
# are dropped or replaced with a console warning instead.
def decode_team(code)
    # Convert from URL-safe base64, ignoring the whitespace a code file may end with
    code = code.strip.gsub("-", "+").gsub("_", "/")
    code += "=" * ((4 - (code.length % 4)) % 4)

    buffer = StringIO.new(code.unpack1("m"))
    party = []

    return party if buffer.size < VERSION_BYTES

    # Read header
    poke_party_version = read_team_code_bytes(buffer, 1).unpack1("C")
    encoding = (read_team_code_bytes(buffer, 1).unpack1("C") & ENCODING_MASK) >> ENCODING_SHIFT
    version_u16 = read_team_code_bytes(buffer, 2).unpack1("n")

    # Only encoding 0 is supported
    raise TeamCodeFormatError, "Encoding #{encoding} isn't supported, only 0" if encoding != 0
    if poke_party_version != POKE_PARTY_FORMAT_VERSION
        raise TeamCodeFormatError, "Format version #{poke_party_version} isn't supported, only #{POKE_PARTY_FORMAT_VERSION}"
    end
    if version_u16 != team_code_game_version
        echoln(_INTL("WARNING: Team code is from game version {1}, but this is version {2}.",
          format_team_code_game_version(version_u16), format_team_code_game_version(team_code_game_version)))
    end

    # Decode each Pokemon
    while buffer.pos < buffer.size
        mon_id = decode_string_id(buffer)
        ability_id = decode_string_id(buffer)
        item1_id = decode_string_id(buffer)
        item1_type_id = decode_string_id(buffer)
        item2_id = decode_string_id(buffer)
        move_ids = Array.new(4) { decode_string_id(buffer) }
        form = read_team_code_bytes(buffer, 1).unpack1("C")

        if party.length >= Settings::MAX_PARTY_SIZE
            raise TeamCodeDataError, _INTL("It has more than {1} Pokémon.", Settings::MAX_PARTY_SIZE)
        end

        # Check every id before building anything, so a bad one refuses the whole code
        raise TeamCodeFormatError, "A Pokémon has no species ID" if mon_id.empty?
        species_data = GameData::Species.get(resolve_team_code_id(GameData::Species, mon_id))
        # The form comes from its own byte, so the species ID names the base species
        raise TeamCodeFormatError, "Species ID #{mon_id} names a form, not a species" if species_data.form != 0
        species = species_data.id
        # get_species_form falls back to the base form when the species has no such form
        if GameData::Species.get_species_form(species, form).form != form
            raise TeamCodeDataError, _INTL("{1} has no form {2} in this version of the game.", species_data.name, form)
        end
        ability = resolve_team_code_id(GameData::Ability, ability_id)
        items = [item1_id, item2_id].map { |id| resolve_team_code_id(GameData::Item, id) }.compact
        item_type = resolve_team_code_id(GameData::Type, item1_type_id)
        moves = move_ids.map { |id| resolve_team_code_id(GameData::Move, id) }.compact

        # Create Pokemon
        mon = Pokemon.new(species, 1) # Level will be set by decode_stats

        # Set form
        mon.form = form

        # Set ability by its index in the species data, so the two stay consistent
        index = ability ? mon.species_data.abilities.index(ability) : 0
        if index.nil?
            echoln(_INTL("WARNING: Illegal ability {1} for species {2} in team code. Using its first ability instead.", ability, species))
            index = 0
        end
        mon.ability_index = index # Also sets the ability

        # Set items, dropping any it can't hold alongside the ones before it
        items.each do |item|
            if mon.legalItems?(mon.items + [item])
                mon.items.push(item)
            else
                echoln(_INTL("WARNING: {1} can't hold item {2} in team code. Dropping it.", species, item))
            end
        end

        # Set item type, which only a type-setting item uses
        if item_type
            if mon.hasTypeSetterItem?
                mon.itemTypeChosen = item_type
            elsif item_type != :NORMAL # encode_team writes NORMAL, the default, for every Pokémon
                echoln(_INTL("WARNING: {1} has item type {2} in team code but no item that sets a type. Dropping it.", species, item_type))
            end
        end

        # Set moves, dropping any it can't learn or already knows
        learnable_moves = mon.species_data.learnable_moves
        legal_moves = []
        moves.each do |move|
            if !learnable_moves.include?(move)
                echoln(_INTL("WARNING: {1} can't learn move {2} in team code. Dropping it.", species, move))
            elsif legal_moves.include?(move)
                echoln(_INTL("WARNING: {1} has move {2} twice in team code. Dropping the repeat.", species, move))
            else
                legal_moves.push(move)
            end
        end
        unless legal_moves.empty?
            # If we have moves specified, remove level 1 moves so that the Pokemon has only the specified moves
            mon.forget_all_moves
            legal_moves.each { |move| mon.learn_move(move) }
        end

        # Decode stats (style points and level)
        decode_stats(mon, buffer)

        # roll any traits we have the happiness threshold for so it's not in limbo later
        # any we haven't unlocked will return nil as appropriate
        mon.trait1
        mon.trait2
        mon.trait3
        mon.like
        mon.dislike

        party.push(mon)
    end

    return party
end

def read_team_code(filename = "Analysis/teamcode.txt")
    begin
        code = File.read(filename)
    rescue SystemCallError => e # Such as a missing file (Errno::ENOENT) or no permission to read it
        echoln(_INTL("WARNING: Could not read team code from {1} ({2})", filename, e.message))
        pbMessage(_INTL("Could not read team code from {1}.", filename))
        return
    end
    begin
        pokemon = decode_team(code)
    rescue TeamCodeFormatError => e
        # internal error in the console
        echoln(_INTL("WARNING: Team code does not match the expected import format ({1}). This is usually caused by using a general Team Code instead of the specific Tectonic format.", e.message))
        # player-facing error message
        pbMessage(_INTL("Error reading team code. Make sure you're using the right format by clicking Advanced > Export for Tectonic on the website."))
        return
    rescue TeamCodeDataError => e
        echoln(_INTL("WARNING: Team code can't be loaded ({1})", e.message))
        pbMessage(_INTL("Couldn't load the team code. {1} The code may come from a different version of the game.", e.message))
        return
    end
    if pokemon.empty?
        pbMessage(_INTL("Could not decode team from code."))
        return
    end
    # Store current party in PC
    $Trainer.party.each do |mon|
        $PokemonStorage.pbStoreCaught(mon)
    end
    $Trainer.party.clear

    # Add new pokemon to party
    pokemon.each do |mon|
        pbAddToPartySilent(mon)
    end
    pbMessage(_INTL("Team code loaded into party."))
end
