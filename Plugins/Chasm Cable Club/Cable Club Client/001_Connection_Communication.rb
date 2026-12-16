require "socket"
require "io/wait"

class Connection
    # A BattleInterruptedError, so a disconnect mid-battle reaches do_battle.
    class Disconnected < PokeBattle_Battle::BattleInterruptedError; end
    class ProtocolError < StandardError; end

    def self.open(host, port)
        # XXX: Non-blocking connect.

        socket = TCPSocket.open(host, port)
        socket.set_encoding("UTF-8")
        connection = Connection.new(socket)
        yield connection
    end

    # How many battles this connection has started. The server keeps one random
    # stream per battle, named by this number, which both peers count alike.
    attr_reader :battle_number

    def initialize(socket)
        @socket = socket
        @recv_parser = Parser.new
        @recv_records = []
        @discard_records = 0
        @battle_number = 0
        @random_values = {}
    end

    # The peers start each battle at their own pace, so the server's random values
    # for a battle can arrive before this client begins it. They are held by
    # battle until that battle takes them; values for a battle already over, such
    # as a batch the peer asked for before a forfeit, are dropped when the next
    # battle begins.
    def begin_battle
        @battle_number += 1
        @random_values.delete_if { |battle, _| battle < @battle_number }
    end

    # The current battle's random values received since the last call.
    def take_random_values
        return @random_values.delete(@battle_number) || []
    end

    def update
        if @socket.nread > 0
            recvd = @socket.recv(4096)
            raise Disconnected, "server disconnected" if recvd.empty?
            @recv_parser.parse(recvd) { |record| @recv_records << record }
        end
        # Process at most one record so that any control flow in the block doesn't cause us to lose records.
        if !@recv_records.empty?
            record = @recv_records.shift
            if record.disconnect?
                reason = begin
                    record.str
                rescue StandardError
                    "unknown error"
                end
                details = []
                details << record.str until record.empty?
                raise Disconnected, details.empty? ? reason : "#{reason}\n#{details.join("\n")}"
            end
            if record.desync?
                reason = begin
                    record.str
                rescue StandardError
                    "unknown reason"
                end
                e = CableClub::DesyncError.new("The other trainer's game desynced: #{reason}")
                e.remote = true
                raise e
            end
            return hold_random_batch(record) if record.random_batch?
            if @discard_records == 0
                yield record
                raise ProtocolError, "Unconsumed input: #{record}" if !record.empty?
            else
                @discard_records -= 1
            end
        end
    end

    def can_send?
        return !@socket.wait_writable.nil?
    end

    def send
        # XXX: Non-blocking send.
        # but note we don't update often so we need some sort of drained?
        # for the send buffer so that we can delay starting the battle.
        writer = RecordWriter.new
        yield writer
        @socket.write_nonblock(writer.line!)
    end

    def discard(n)
        raise "Cannot discard #{n} messages." if n < 0
        @discard_records += n
    end

    def dispose
        @socket.close
        @parser = nil
    end

    private

    # A :random_batch holds its battle's number, a count, then that many raw values.
    def hold_random_batch(record)
        record.sym
        battle = record.int
        values = Array.new(record.int) { record.int }
        raise ProtocolError, "Unconsumed input: #{record}" if !record.empty?
        (@random_values[battle] ||= []).concat(values)
    end
end

class Parser
    def initialize
        @buffer = ""
    end

    def parse(data)
        return if data.empty?
        lines = data.split("\n", -1)
        lines[0].insert(0, @buffer)
        @buffer = lines.pop
        lines.each do |line|
            yield RecordParser.new(line) if !line.empty?
        end
    end
end

class RecordParser
    def initialize(data)
        @fields = []
        field = ""
        escape = false
        # each_char and chars don't exist.
        (0...data.length).each do |i|
            char = data[i].chr
            if char == "," && !escape
                @fields << field
                field = ""
            elsif char == "\\" && !escape
                escape = true
            else
                char = "\n" if escape && char == "n"
                field += char
                escape = false
            end
        end
        @fields << field
        @fields.reverse!
    end

    def empty?; return @fields.empty? end

    def disconnect?
        if @fields.last == "disconnect"
            @fields.pop
            return true
        else
            return false
        end
    end

    def desync?
        if @fields.last == "desync"
            @fields.pop
            return true
        else
            return false
        end
    end

    # Unlike disconnect? and desync?, leaves the field in place.
    def random_batch?
        return @fields.last == "random_batch"
    end

    def nil_or(t)
        raise Connection::ProtocolError, "Expected nil or #{t}, got EOL" if @fields.empty?
        if @fields.last.empty?
            @fields.pop
            return nil
        else
            return send(t)
        end
    end

    def bool
        raise Connection::ProtocolError, "Expected bool, got EOL" if @fields.empty?
        field = @fields.pop
        if field == "true"
            return true
        elsif field == "false"
            return false
        else
            raise Connection::ProtocolError, "Expected bool, got #{field}"
        end
    end

    def int
        raise Connection::ProtocolError, "Expected int, got EOL" if @fields.empty?
        field = @fields.pop
        begin
            return Integer(field)
        rescue StandardError
            raise Connection::ProtocolError, "Expected int, got #{field}"
        end
    end

    def str
        raise Connection::ProtocolError, "Expected str, got EOL" if @fields.empty?
        @fields.pop
    end

    def sym
        raise Connection::ProtocolError, "Expected sym, got EOL" if @fields.empty?
        @fields.pop.to_sym
    end

    def to_s; @fields.reverse.join(", ") end
end

class RecordWriter
    def initialize
        @fields = []
    end

    def line!
        line = @fields.map { |field| escape(field) }.join(",")
        line += "\n"
        @fields = []
        return line
    end

    # A line break is written as \n, since a record ends at the first one.
    def escape(s)
        return s.gsub(/[\\,\n]/) { |c| c == "\n" ? "\\n" : "\\#{c}" }
    end

    def nil_or(t, o)
        if o.nil?
            @fields << ""
        else
            send(t, o)
        end
    end

    def bool(b); @fields << b.to_s end
    def int(i); @fields << i.to_s end
    def str(s) @fields << s end
    def sym(s); @fields << s.to_s end
end
