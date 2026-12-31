# The Friends List: opponents' public trainer IDs, saved under names the player
# chooses. Managed from the Cable Club PC, offered when connecting, and added to
# after a battle (CableClubScreen).

# The saved {id => name} pairs. Saved with the game on $PokemonGlobal.
class CableClubFriendsList
    def self.valid_id?(id)
        return id.match?(/\A[0-9]{5}\z/)
    end

    # Without backslashes, since pbMessage would run any control codes in the name, and a
    # partner's name comes from their game.
    def self.clean_name(name)
        return name.delete("\\")
    end

    def initialize
        @entries = {}
    end

    # Replaces the name of an ID already listed.
    def add(id, name)
        @entries[id] = name
    end

    # Gives a friend a different ID, such as when they start playing from another save,
    # keeping their place in the list. Replaces any friend already listed under it.
    def update_id(old_id, new_id)
        @entries.delete(new_id)
        @entries.transform_keys!(old_id => new_id)
    end

    def remove(id)
        @entries.delete(id)
    end

    def include?(id)
        return @entries.key?(id)
    end

    def name_for(id)
        return @entries[id]
    end

    # In the order added.
    def ids
        return @entries.keys
    end

    # Each friend as shown in a menu, in the same order as ids.
    def labels
        return @entries.map { |id, name| _INTL("{1} ({2})", name, id) }
    end

    def empty?
        return @entries.empty?
    end
end

def pbManageFriendsList
    friends = $PokemonGlobal.cable_club_friends_list
    command = 0
    loop do
        cmds = [_INTL("Add Friend")]
        cmds.push(_INTL("Edit Friends")) if !friends.empty?
        cmds.push(_INTL("Cancel"))
        command = pbMessage(_INTL("What do you want to do with your Friends List?"), cmds, cmds.length, nil, command)
        break if command == cmds.length - 1
        if command == 0
            pbAddFriend(friends)
        else
            index = pbMessage(_INTL("Which friend?"), friends.labels, -1)
            pbEditFriend(friends, friends.ids[index]) if index >= 0
            command = 0 if friends.empty? # Edit Friends is gone, leaving Cancel in its place
        end
    end
end

def pbEnterFriendName(initial_name = "")
    name = pbEnterText(_INTL("Save this friend as?"), 0, Settings::MAX_PLAYER_NAME_SIZE, initial_name)
    return CableClubFriendsList.clean_name(name)
end

def pbAddFriend(friends)
    id = pbEnterFriendID(friends, _INTL("Friend's ID"))
    return if !id
    name = pbEnterFriendName
    return if name.empty?
    friends.add(id, name)
    pbMessage(_INTL("{1} was added to your Friends List.", name))
end

# Asks for an ID to list a friend under, checking before replacing another friend. nil if
# the player backs out, leaves current_id as it was, or enters an invalid ID.
def pbEnterFriendID(friends, helptext, current_id = "")
    id = pbEnterText(helptext, 0, 5, current_id)
    return nil if id.empty? || id == current_id
    if !CableClubFriendsList.valid_id?(id)
        pbMessage(_INTL("Please enter a valid trainer ID of 5 digits."))
        return nil
    end
    if friends.include?(id)
        msg = _INTL("{1} is already on your Friends List as \"{2}\". Overwrite?", id, friends.name_for(id))
        return nil if !pbConfirmMessage(msg)
    end
    return id
end

def pbEditFriend(friends, id)
    command = 0
    loop do
        name = friends.name_for(id)
        cmds = [_INTL("Rename"), _INTL("Change ID"), _INTL("Remove"), _INTL("Back")]
        command = pbMessage(_INTL("{1} ({2})", name, id), cmds, cmds.length, nil, command)
        case command
        when 0
            new_name = pbEnterFriendName(name)
            friends.add(id, new_name) if !new_name.empty?
        when 1
            new_id = pbEnterFriendID(friends, _INTL("New ID for {1}", name), id)
            next if !new_id
            friends.update_id(id, new_id)
            id = new_id
        when 2
            next if !pbConfirmMessage(_INTL("Remove {1} from your Friends List?", name))
            friends.remove(id)
            break
        else
            break
        end
    end
end
