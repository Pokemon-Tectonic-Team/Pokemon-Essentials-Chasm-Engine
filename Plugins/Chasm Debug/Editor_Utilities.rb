def pbGetLegalMoves(species)
    species_data = GameData::Species.get(species)
    moves = []
    return moves if !species_data
    species_data.level_moves.each { |m| moves.push(m[1]) }
    species_data.tutor_moves.each { |m| moves.push(m) }
    babyspecies = species_data.get_baby_species
    GameData::Species.get(babyspecies).line_moves.each { |m| moves.push(m) }
    moves |= []   # Remove duplicates
    return moves
  end
  
  def pbSafeCopyFile(x,y,z=nil)
    if safeExists?(x)
      safetocopy = true
      filedata = nil
      if safeExists?(y)
        different = false
        if FileTest.size(x)!=FileTest.size(y)
          different = true
        else
          filedata2 = ""
          File.open(x,"rb") { |f| filedata  = f.read }
          File.open(y,"rb") { |f| filedata2 = f.read }
          different = true if filedata!=filedata2
        end
        if different
          safetocopy=pbConfirmMessage(_INTL("A different file named '{1}' already exists. Overwrite it?",y))
        else
          # No need to copy
          return
        end
      end
      if safetocopy
        if !filedata
          File.open(x,"rb") { |f| filedata = f.read }
        end
        File.open((z) ? z : y,"wb") { |f| f.write(filedata) }
      end
    end
  end
  
  def pbAllocateAnimation(animations,name)
    for i in 1...animations.length
      anim = animations[i]
      return i if !anim
  #    if name && name!="" && anim.name==name
  #      # use animation with same name
  #      return i
  #    end
      if anim.length==1 && anim[0].length==2 && anim.name==""
        # assume empty
        return i
      end
    end
    oldlength = animations.length
    animations.resize(10)
    return oldlength
  end
  
  def pbMapTree
    mapinfos = pbLoadMapInfos
    maplevels = []
    retarray = []
    for i in mapinfos.keys
      info = mapinfos[i]
      level = -1
      while info
        info = mapinfos[info.parent_id]
        level += 1
      end
      if level>=0
        info = mapinfos[i]
        maplevels.push([i,level,info.parent_id,info.order])
      end
    end
    maplevels.sort! { |a,b|
      next a[1]<=>b[1] if a[1]!=b[1] # level
      next a[2]<=>b[2] if a[2]!=b[2] # parent ID
      next a[3]<=>b[3] # order
    }
    stack = []
    stack.push(0,0)
    while stack.length>0
      parent = stack[stack.length-1]
      index = stack[stack.length-2]
      if index>=maplevels.length
        stack.pop
        stack.pop
        next
      end
      maplevel = maplevels[index]
      stack[stack.length-2] += 1
      if maplevel[2]!=parent
        stack.pop
        stack.pop
        next
      end
      retarray.push([maplevel[0],mapinfos[maplevel[0]].name,maplevel[1]])
      for i in index+1...maplevels.length
        if maplevels[i][2]==maplevel[0]
          stack.push(i)
          stack.push(maplevel[0])
          break
        end
      end
    end
    return retarray
  end
  
  #===============================================================================
  # General list methods
  #===============================================================================
  def pbCommands3(cmdwindow,commands,cmdIfCancel,defaultindex=-1,noresize=false)
    cmdwindow.commands = commands
    cmdwindow.index    = defaultindex if defaultindex>=0
    cmdwindow.x        = 0
    cmdwindow.y        = 0
    if noresize
      cmdwindow.height = Graphics.height
    else
      cmdwindow.width  = Graphics.width/2
    end
    cmdwindow.height   = Graphics.height if cmdwindow.height>Graphics.height
    cmdwindow.z        = 99999
    cmdwindow.visible  = true
    cmdwindow.active   = true
    command = 0
    loop do
      Graphics.update
      Input.update
      cmdwindow.update
      if Input.trigger?(Input::SPECIAL)
      searchListWindow(cmdwindow)
      command = [5,cmdwindow.index]
      break
      elsif Input.press?(Input::ACTION)
        if Input.repeat?(Input::UP)
          command = [1,cmdwindow.index]
          break
        elsif Input.repeat?(Input::DOWN)
          command = [2,cmdwindow.index]
          break
        elsif Input.trigger?(Input::LEFT)
          command = [3,cmdwindow.index]
          break
        elsif Input.trigger?(Input::RIGHT)
          command = [4,cmdwindow.index]
          break
        end
      elsif Input.trigger?(Input::BACK)
        if cmdIfCancel>0
          command = [0,cmdIfCancel-1]
          break
        elsif cmdIfCancel<0
          command = [0,cmdIfCancel]
          break
        end
      elsif Input.trigger?(Input::USE)
        command = [0,cmdwindow.index]
        break
      end
    end
    ret = command
    cmdwindow.active = false
    return ret
  end
