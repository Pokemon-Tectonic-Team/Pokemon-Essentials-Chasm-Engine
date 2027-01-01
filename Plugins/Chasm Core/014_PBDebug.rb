module PBDebug
    @log = []

    def self.logonerr
        yield
        return true
    rescue StandardError
        PBDebug.log("")
        PBDebug.log("**Exception: #{$!.message}")
        PBDebug.log($!.backtrace.inspect)
        PBDebug.log("")
        #      if $INTERNAL
        pbSEPlay("PC close")
        pbPrintException($!)
        #      end
        PBDebug.flush
        return false
    end

    def self.flush
        if $DEBUG && $INTERNAL && !@log.empty?
            File.open("Data/debuglog.txt", "a+b") { |f| f.write(@log.to_s) }
        end
        @log.clear
    end

    def self.log(msg)
        if $DEBUG
            echoln("#{msg}\n")
            if $INTERNAL
                @log.push("#{msg}\r\n")
                PBDebug.flush
            end
        end
    end

    def self.dump(msg)
        if $DEBUG && $INTERNAL
            File.open("Data/dumplog.txt", "a+b") { |f| f.write("#{msg}\r\n") }
        end
    end
end
