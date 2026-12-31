# Pokemon are assumed to be at this level for calculating EHP
EHP_LEVEL = 50

SEARCHES_STACK = true

LEVEL_CAPS = [15,20,25,30,35,40,45,50,55,60,65,70]
  
ITEMS_AVAILABLE_BY_CAP = {
	35 => [:FIRESTONE,:WATERSTONE,:LEAFSTONE,:THUNDERSTONE,:DAWNSTONE,
	:DUSKSTONE,:SUNSTONE,:SHINYSTONE,:ICESTONE,:MOONSTONE,:ALOLANWREATH,:GALARICAWREATH], # Stones from Chasm ID challenges
	40 => [:NINJASCARF,:KNIGHTHELMET], # Found surfing
	55 => [:DIAMONDTIARA], # Avatar of Diancie
}

SURFING_LEVEL = 35

def hidden_map_encounter_switch_hash
	return {
		# MAP_ID => SWITCH_NUMBER_STORED_IN_GLOBAL_CONSTANT
	}
end