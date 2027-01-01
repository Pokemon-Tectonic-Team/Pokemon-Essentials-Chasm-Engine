require_relative "../support/test_helper"

# Constants for HandlerHash to resolve, as a game module's would be
module EventSystemTestRecords
    ALPHA = Object.new
    BETA = Object.new
end

class EventTest < Minitest::Test
    def test_trigger_passes_the_sender_and_the_other_arguments_as_an_array
        seen = []
        event = Event.new

        assert_same event, event + proc { |sender, params| seen.push([sender, params]) }
        event.trigger("sender", 1, 2)

        assert_equal [["sender", [1, 2]]], seen
    end

    def test_trigger_spreads_arguments_into_a_callback_of_matching_arity
        seen = []
        event = Event.new

        assert_same event, event + proc { |sender, a, b| seen.push([sender, a, b]) }
        event.trigger("sender", 1, 2)

        assert_equal [["sender", 1, 2]], seen
    end

    def test_trigger_falls_back_to_the_params_array_when_the_arity_differs
        seen = []
        event = Event.new

        assert_same event, event + proc { |sender, a, b| seen.push([sender, a, b]) }
        event.trigger("sender", 1)

        assert_equal [["sender", [1], nil]], seen
    end

    def test_trigger2_spreads_every_argument
        seen = []
        event = Event.new

        assert_same event, event + proc { |sender, a| seen.push([sender, a]) }
        event.trigger2("sender", 1)

        assert_equal [["sender", 1]], seen
    end

    def test_adding_the_same_handler_twice_keeps_one
        calls = 0
        handler = proc { calls += 1 }
        event = Event.new

        assert_same event, event + handler
        assert_same event, event + handler
        event.trigger(nil)

        assert_equal 1, calls
    end

    def test_minus_removes_the_handler
        calls = 0
        handler = proc { calls += 1 }
        event = Event.new

        assert_same event, event + handler
        assert_same event, event - handler
        event.trigger(nil)

        assert_equal 0, calls
    end

    def test_set_replaces_every_handler
        calls = []
        event = Event.new

        assert_same event, event + proc { calls.push(:old) }
        event.set(proc { calls.push(:new) })
        event.trigger(nil)

        assert_equal [:new], calls
    end

    def test_clear_removes_every_handler
        calls = 0
        event = Event.new

        assert_same event, event + proc { calls += 1 }
        event.clear
        event.trigger(nil)

        assert_equal 0, calls
    end
end

class HandlerHashTest < Minitest::Test
    def setup
        @handlers = HandlerHash.new("EventSystemTestRecords")
    end

    def test_a_symbol_handler_is_found_by_symbol_and_by_record
        handler = proc {}
        @handlers.add(:ALPHA, handler)

        assert_same handler, @handlers[:ALPHA]
        assert_same handler, @handlers[EventSystemTestRecords::ALPHA]
    end

    def test_a_record_handler_is_found_by_its_symbol
        handler = proc {}
        @handlers.add(EventSystemTestRecords::ALPHA, handler)

        assert_same handler, @handlers[:ALPHA]
    end

    def test_a_string_key_resolves_like_a_symbol
        handler = proc {}
        @handlers.add("ALPHA", handler)

        assert_same handler, @handlers[:ALPHA]
    end

    def test_an_unresolvable_symbol_is_kept_as_itself
        handler = proc {}
        @handlers.add(:NOPE, handler)

        assert_same handler, @handlers[:NOPE]
    end

    def test_addif_answers_for_an_unregistered_record
        handler = proc {}
        @handlers.addIf(->(id) { id == EventSystemTestRecords::BETA }, handler)

        assert_same handler, @handlers[:BETA]
        assert_nil @handlers[:ALPHA]
    end

    def test_a_registered_handler_beats_addif
        registered = proc {}
        @handlers.add(:ALPHA, registered)
        @handlers.addIf(->(_id) { true }, proc {})

        assert_same registered, @handlers[:ALPHA]
    end

    def test_trigger_calls_the_handler_with_the_resolved_record
        seen = []
        @handlers.add(:ALPHA, ->(record, *args) { seen.push([record, args]) })
        @handlers.trigger(:ALPHA, 1, 2)

        assert_equal [[EventSystemTestRecords::ALPHA, [1, 2]]], seen
    end

    def test_trigger_passes_nil_for_an_unresolvable_symbol
        seen = []
        @handlers.add(:NOPE, ->(key, *) { seen.push(key) })
        @handlers.trigger(:NOPE)

        assert_equal [nil], seen
    end

    def test_trigger_without_a_handler_returns_nil
        assert_nil @handlers.trigger(:ALPHA)
    end

    def test_copy_registers_the_handler_under_each_destination
        handler = proc {}
        @handlers.add(:ALPHA, handler)
        @handlers.copy(:ALPHA, :BETA)

        assert_same handler, @handlers[:BETA]
    end

    def test_copy_without_a_source_handler_does_nothing
        @handlers.copy(:ALPHA, :BETA)

        assert_nil @handlers[:BETA]
    end

    def test_clear_removes_the_handlers
        @handlers.add(:ALPHA, proc {})
        @handlers.clear

        assert_nil @handlers[:ALPHA]
    end

    def test_a_hash_handler_is_stored
        handler = { key: :value }
        @handlers.add(:ALPHA, handler)

        assert_same handler, @handlers[:ALPHA]
    end

    def test_add_without_a_valid_handler_raises
        assert_raises(ArgumentError) { @handlers.add(:ALPHA, "not a handler") }
    end

    def test_addif_without_a_valid_handler_raises
        assert_raises(ArgumentError) { @handlers.addIf(->(_) { true }, "not a handler") }
    end
end

HandlerHash2Record = Struct.new(:id)

class HandlerHash2Test < Minitest::Test
    def setup
        @handlers = HandlerHash2.new
    end

    def test_a_handler_is_found_by_its_symbol
        handler = proc {}
        @handlers.add(:ALPHA, handler)

        assert_same handler, @handlers[:ALPHA]
    end

    def test_a_record_is_looked_up_by_its_id
        handler = proc {}
        @handlers.add(:ALPHA, handler)

        assert_same handler, @handlers[HandlerHash2Record.new(:ALPHA)]
    end

    def test_trigger_passes_the_symbol_and_arguments
        seen = []
        @handlers.add(:ALPHA, ->(sym, *args) { seen.push([sym, args]) })
        @handlers.trigger(:ALPHA, 1)

        assert_equal [[:ALPHA, [1]]], seen
    end

    def test_trigger_resolves_a_records_id
        seen = []
        @handlers.add(:ALPHA, ->(sym, *) { seen.push(sym) })
        @handlers.trigger(HandlerHash2Record.new(:ALPHA))

        assert_equal [:ALPHA], seen
    end

    def test_addif_answers_for_an_unregistered_symbol
        handler = proc {}
        @handlers.addIf(->(sym) { sym == :BETA }, handler)

        assert_same handler, @handlers[:BETA]
        assert_nil @handlers[:ALPHA]
    end

    def test_has_key
        @handlers.add(:ALPHA, proc {})

        assert @handlers.hasKey?(:ALPHA)
        refute @handlers.hasKey?(:BETA)
    end

    def test_each_key_yields_the_registered_symbols
        @handlers.add(:ALPHA, proc {})
        @handlers.add(:BETA, proc {})
        keys = []
        @handlers.eachKey { |key| keys.push(key) }

        assert_equal [:ALPHA, :BETA], keys
    end

    def test_copy_registers_the_handler_under_each_destination
        handler = proc {}
        @handlers.add(:ALPHA, handler)
        @handlers.copy(:ALPHA, :BETA)

        assert_same handler, @handlers[:BETA]
    end

    def test_clear_removes_the_handlers
        @handlers.add(:ALPHA, proc {})
        @handlers.clear

        refute @handlers.hasKey?(:ALPHA)
    end

    def test_add_without_a_valid_handler_raises
        assert_raises(ArgumentError) { @handlers.add(:ALPHA, 42) }
    end
end

class HandlerHashBasicTest < Minitest::Test
    def setup
        @handlers = HandlerHashBasic.new
    end

    def test_a_handler_is_found_by_its_key
        handler = proc {}
        @handlers.add(:ALPHA, handler)

        assert_same handler, @handlers[:ALPHA]
    end

    def test_any_object_can_be_a_key
        key = Object.new
        handler = proc {}
        @handlers.add(key, handler)

        assert_same handler, @handlers[key]
    end

    def test_each_yields_keys_in_insertion_order
        @handlers.add(:B, proc {})
        @handlers.add(:A, proc {})
        seen = {}
        @handlers.each { |key, handler| seen[key] = handler }

        assert_equal [:B, :A], seen.keys
    end

    def test_re_adding_a_key_replaces_the_handler_without_moving_it
        second = proc {}
        @handlers.add(:A, proc {})
        @handlers.add(:B, proc {})
        @handlers.add(:A, second)
        seen = {}
        @handlers.each { |key, handler| seen[key] = handler }

        assert_equal [:A, :B], seen.keys
        assert_same second, seen[:A]
    end

    def test_nil_and_empty_string_keys_are_ignored
        @handlers.add(nil, proc {})
        @handlers.add("", proc {})
        seen = {}
        @handlers.each { |key, handler| seen[key] = handler }

        assert_empty seen
    end

    def test_trigger_calls_the_handler_without_the_key
        seen = []
        @handlers.add(:ALPHA, ->(*args) { seen.push(args) })
        @handlers.trigger(:ALPHA, 1, 2)

        assert_equal [[1, 2]], seen
    end

    def test_addif_answers_for_an_unregistered_key
        handler = proc {}
        @handlers.addIf(->(key) { key == :BETA }, handler)

        assert_same handler, @handlers[:BETA]
    end

    def test_copy_registers_the_handler_under_each_destination
        handler = proc {}
        @handlers.add(:ALPHA, handler)
        @handlers.copy(:ALPHA, :BETA)

        assert_same handler, @handlers[:BETA]
    end

    def test_clear_removes_the_handlers_and_their_order
        @handlers.add(:ALPHA, proc {})
        @handlers.clear
        seen = {}
        @handlers.each { |key, handler| seen[key] = handler }

        assert_nil @handlers[:ALPHA]
        assert_empty seen
    end

    def test_add_without_a_valid_handler_raises
        assert_raises(ArgumentError) { @handlers.add(:ALPHA, 42) }
    end
end
