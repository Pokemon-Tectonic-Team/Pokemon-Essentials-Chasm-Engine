# Standalone tests for cable_club_v19.py.
# Run with: python Tests/cable_club_v19_test.py

import os
import socket
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import cable_club_v19 as cc

PRESETS_DIR = os.path.join(os.path.dirname(__file__), "..", "OnlinePresets")


class CountingRng:
    """Hands out 0, 1, 2, ... so a test can tell which values were issued."""

    def __init__(self):
        self.next = 0

    def getrandbits(self, _bits):
        self.next += 1
        return self.next - 1


class RandomStreamTest(unittest.TestCase):
    def setUp(self):
        self.stream = cc.RandomStream(CountingRng())

    def test_a_request_gets_the_values_it_wants(self):
        self.assertEqual(self.stream.values_for(1, 3), [0, 1, 2])

    def test_the_peers_request_for_the_same_values_gets_none(self):
        self.stream.values_for(1, 3)
        self.assertEqual(self.stream.values_for(1, 3), [])

    def test_a_request_for_more_gets_only_the_values_past_those_issued(self):
        self.stream.values_for(1, 3)
        self.assertEqual(self.stream.values_for(1, 5), [3, 4])

    def test_a_new_battle_starts_its_count_again(self):
        self.stream.values_for(1, 3)
        self.assertEqual(self.stream.values_for(2, 2), [3, 4])

    def test_a_request_from_an_earlier_battle_gets_none(self):
        self.stream.values_for(1, 1)
        self.stream.values_for(2, 1)
        self.assertEqual(self.stream.values_for(1, 5), [])

    def test_a_request_past_the_next_battle_gets_none(self):
        self.assertEqual(self.stream.values_for(2, 5), [])
        self.assertEqual(self.stream.values_for(1, 1), [0])

    def test_a_batch_holds_at_most_the_cap(self):
        values = self.stream.values_for(1, cc.MAX_RANDOM_BATCH + 10)
        self.assertEqual(len(values), cc.MAX_RANDOM_BATCH)


class RecordEscapingTest(unittest.TestCase):
    def test_commas_backslashes_and_newlines_survive_a_round_trip(self):
        fields = ["a,b", "c\\d", "plain", "", "ends\\", ",", "two\nlines", "\n", "back\\nslash", "\\\n"]
        line = ",".join(cc.RecordWriter.escape(f) for f in fields)
        self.assertEqual(cc.RecordParser(line).raw_all(), fields)

    def test_a_line_is_escaped_as_the_client_escapes_it(self):
        self.assertEqual(cc.RecordWriter.escape("a,b\\c\nd"), "a\\,b\\\\c\\nd")


VALID_RULE_FILE = "[Light Cup]\nDescription = Max level 50\nPartySize = 3,3\n"


class RulesLoadingTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = tmp.name

    def write(self, name, text):
        with open(os.path.join(self.dir, name), "w", encoding="utf-8") as f:
            f.write(text)

    def load(self, previous_rules=None):
        """The rules loaded from the folder, and the errors logged."""
        _, files = cc.find_changed_files(self.dir, {})
        with self.assertLogs(level="ERROR") as logs:
            rules = cc.load_rules_files(self.dir, files, previous_rules)
        return rules, logs.output

    def load_cleanly(self, previous_rules=None):
        _, files = cc.find_changed_files(self.dir, {})
        with self.assertNoLogs(level="ERROR"):
            return cc.load_rules_files(self.dir, files, previous_rules)

    # The fields go to the client as they are, so they follow CableClub.parse_battle_rule's order.
    def test_the_presets_load_in_the_wire_order(self):
        _, files = cc.find_changed_files(PRESETS_DIR, {})
        expected = {
            "singles.rules": [
                *("Restricted Singles", "Single battle w/ no legendaries @ Lv 70", "30", "1", "6"),
                *("FixedLevelAdjustment;int;70", "", "1", "NoLegendaryRestriction", "0"),
            ],
            "doubles.rules": [
                *("Restricted Doubles", "Double battle w/ one legendary @ Lv 70", "30", "1", "6"),
                *("FixedLevelAdjustment;int;70", "double", "0", "1", "RestrictedLegendsRestriction;int;1"),
            ],
        }
        self.assertEqual(cc.load_rules_files(PRESETS_DIR, files), expected)

    def test_a_repeated_key_gives_a_rule_per_line(self):
        self.write(
            "cup.rules",
            VALID_RULE_FILE
            + "# Both of these apply.\n\n"
            + "PokemonRules = MaximumLevelRestriction,50\nPokemonRules = BannedSpeciesRestriction,MEWTWO,MEW\n",
        )
        rule = self.load_cleanly()["cup.rules"]
        self.assertEqual(
            rule[7:], ["2", "MaximumLevelRestriction;int;50", "BannedSpeciesRestriction;sym;MEWTWO;sym;MEW", "0"]
        )

    def test_a_file_is_read_as_utf_8_with_or_without_a_byte_order_mark(self):
        self.write("plain.rules", "[Pokémon Cup]\nDescription = x\nPartySize = 3,3\n")
        self.write("marked.rules", "\ufeff[Pokémon Cup]\nDescription = x\nPartySize = 3,3\n")
        self.assertEqual({rule[0] for rule in self.load_cleanly().values()}, {"Pokémon Cup"})

    def test_only_rules_files_are_loaded(self):
        self.write("cup.rules", VALID_RULE_FILE)
        self.write("cup.rules.bak", VALID_RULE_FILE)
        self.write(".cup.rules.swp", "binary junk")
        os.mkdir(os.path.join(self.dir, "old.rules"))
        self.assertEqual(list(self.load_cleanly()), ["cup.rules"])

    def test_a_reload_replaces_an_edited_rule_and_drops_a_deleted_one(self):
        self.write("cup.rules", VALID_RULE_FILE)
        rules = self.load_cleanly({"cup.rules": ["previous"], "gone.rules": ["previous"]})
        self.assertEqual({name: rule[0] for name, rule in rules.items()}, {"cup.rules": "Light Cup"})

    def test_malformed_files_are_skipped(self):
        self.write("good.rules", VALID_RULE_FILE)
        self.write("no_header.rules", "Description = x\nPartySize = 3,3\n")
        self.write("two_headers.rules", VALID_RULE_FILE + "[Heavy Cup]\n")
        self.write("no_description.rules", "[A]\nPartySize = 3,3\n")
        self.write("no_party_size.rules", "[B]\nDescription = x\n")
        self.write("no_value.rules", VALID_RULE_FILE + "PokemonRules\n")
        self.write("bad_clause.rules", VALID_RULE_FILE + "PokemonRules = ,50\n")
        rules, logs = self.load()
        self.assertEqual((list(rules), len(logs)), (["good.rules"], 6))

    def test_a_reload_keeps_the_previous_rule_of_a_broken_file(self):
        self.write("cup.rules", "[Cup]\nDescription = x\nPartySize = 3\n")
        rules, logs = self.load({"cup.rules": ["previous"]})
        self.assertEqual(rules, {"cup.rules": ["previous"]})
        self.assertIn("keeping its previous version", logs[0])


class RuleCompilingTest(unittest.TestCase):
    def test_invalid_party_sizes_are_rejected(self):
        for party_size in ["3", "a,3", "-1,3", "5,3", "0,0", "1,2,3", "٣,٣"]:
            data = {"Name": ["Cup"], "Description": ["x"], "PartySize": [party_size]}
            with self.subTest(party_size=party_size), self.assertRaises(ValueError):
                cc.compile_rule(data)

    def test_a_team_preview_that_is_not_a_number_is_rejected(self):
        for team_preview in ["thirty", "-1", ""]:
            data = {"Name": ["Cup"], "Description": ["x"], "PartySize": ["1,6"], "TeamPreview": [team_preview]}
            with self.subTest(team_preview=team_preview), self.assertRaises(ValueError):
                cc.compile_rule(data)

    def test_name_and_description_escapes_are_read(self):
        rule = cc.compile_rule({"Name": ["A \\\\ B"], "Description": ['say \\"hi\\"'], "PartySize": ["1,6"]})
        self.assertEqual(rule[:2], ["A \\ B", 'say "hi"'])

    def test_clauses_are_encoded_with_their_arguments_types(self):
        clauses = {
            "NoLegendaryRestriction": "NoLegendaryRestriction",
            "FixedLevelAdjustment,70": "FixedLevelAdjustment;int;70",
            "HeightRestriction,1.5": "HeightRestriction;float;1.5",
            'Foo, -1, true, "a,b", MEW': "Foo;int;-1;bool;true;str;a,b;sym;MEW",
        }
        self.assertEqual({clause: cc.encode_rule_clause(clause) for clause in clauses}, clauses)

    def test_an_escaped_quote_does_not_end_a_quoted_field(self):
        self.assertEqual(cc.split_rule_fields('Foo,"a\\",b",C'), ["Foo", '"a\\",b"', "C"])
        self.assertEqual(cc.infer_rule_arg('"a\\",b\\\\"'), ("str", 'a",b\\'))

    def test_an_unterminated_quote_is_rejected(self):
        for clause in ['Foo,"a,b', 'Foo,"a\\"']:
            with self.subTest(clause=clause), self.assertRaises(ValueError):
                cc.split_rule_fields(clause)

    def test_unknown_or_dangling_escapes_are_rejected(self):
        for text in ["a\\n", "a\\", "\\x"]:
            with self.subTest(text=text), self.assertRaises(ValueError):
                cc.unescape_rule_text(text)


class PartyValidationTest(unittest.TestCase):
    PBS_FILES = ("abilities", "abilities_new", "moves", "moves_new", "moves_primeval", "items")

    def setUp(self):
        with tempfile.TemporaryDirectory() as pbs_dir:
            for name in self.PBS_FILES:
                with open(os.path.join(pbs_dir, f"{name}.txt"), "w", encoding="utf-8") as f:
                    f.write("")
            with open(os.path.join(pbs_dir, "pokemon_server.txt"), "w", encoding="utf-8") as f:
                f.write("[PIKACHU]\ngender_ratio = Female50Percent\nabilities = STATIC\nmoves = THUNDERBOLT\n")
                f.write("[RAICHU]\ngender_ratio = Female50Percent\nabilities = STATIC\nmoves = THUNDERBOLT\n")
                f.write("forms = 0,1\n")
            self.validate = cc.make_party_validator(pbs_dir)

    @staticmethod
    def party(species, form):
        """A one-Pokémon party record, valid but for what the arguments make it."""
        owner = ("A", "0", "0")  # name, gender, exp
        items_and_moves = ("", "", "", "0", "0")  # two items, item type, move counts
        identity = ("0", "", "", "", "", "")  # gender, shiny, ability, its index, nature, nature stats
        stats = ("0",) * 6 + ("0", "", "")  # SP, happiness, name, ball
        obtain = ("0", "0", "0", "", "0", "0")  # steps to hatch, mode, map, text, level, hatched map
        contest = ("0",) * 6
        fields = ("1", species, "50", "0", "0", *owner, str(form), *items_and_moves, *identity, *stats)
        return cc.RecordParser(",".join((*fields, *obtain, *contest, "false")))

    def test_an_unknown_species_is_the_only_error_reported(self):
        self.assertEqual(self.validate(cc.RecordParser("1,MISSINGNO,50,0")), ["Invalid species: MISSINGNO"])

    def test_a_species_without_a_forms_line_takes_any_form(self):
        self.assertEqual(self.validate(self.party("PIKACHU", 5)), [])

    def test_a_species_with_a_forms_line_takes_a_listed_form(self):
        self.assertEqual(self.validate(self.party("RAICHU", 1)), [])

    def test_a_species_with_a_forms_line_refuses_an_unlisted_form(self):
        self.assertEqual(self.validate(self.party("RAICHU", 2)), ["RAICHU | Invalid form: 2"])


def server_without_data():
    """A server with empty PBS files and no rules."""
    with tempfile.TemporaryDirectory() as pbs_dir:
        for name in (*PartyValidationTest.PBS_FILES, "pokemon_server"):
            with open(os.path.join(pbs_dir, f"{name}.txt"), "w", encoding="utf-8") as f:
                f.write("")
        return cc.Server("127.0.0.1", 0, pbs_dir, os.path.join(pbs_dir, "no_rules"))


class ServerReceiveTest(unittest.TestCase):
    def setUp(self):
        self.server = server_without_data()
        self.messages = []
        self.server.handlers[cc.Connecting] = lambda _s, _st, message: self.messages.append(message)
        self.listener = socket.create_server(("127.0.0.1", 0))
        self.client, self.server_end = socket.socketpair()
        self.server.clients[self.server_end] = cc.State(("127.0.0.1", 0))

    def tearDown(self):
        for s in (self.listener, self.client, self.server_end):
            s.close()

    def receive(self, data):
        self.client.sendall(data)
        self.server.loop(self.listener)

    def test_each_complete_line_is_handled_as_one_message(self):
        self.receive(b"one\ntwo\n")
        self.assertEqual(self.messages, [b"one", b"two"])

    def test_a_line_split_across_reads_is_handled_once_it_ends(self):
        self.receive(b"one\ntw")
        self.assertEqual(self.messages, [b"one"])
        self.receive(b"o\n")
        self.assertEqual(self.messages, [b"one", b"two"])


class PluginMatchingTest(unittest.TestCase):
    """Two players search for each other, each with their own plugins."""

    def setUp(self):
        self.server = server_without_data()
        self.sockets = []

    def tearDown(self):
        for s in self.sockets:
            s.close()

    def search(self, own_id, peer_id, plugins):
        """Send a player's search to the server, and return their end of the connection and the server's."""
        client, server_end = socket.socketpair()
        client.settimeout(5)
        self.sockets += [client, server_end]
        st = self.server.clients[server_end] = cc.State(("127.0.0.1", 0))
        plugin_fields = [field for plugin in plugins.items() for field in plugin]
        fields = ["find", "0.0.1", str(len(plugins)), *plugin_fields, str(peer_id), "Luna", str(own_id), "PLAYER"]
        self.server.handle_connecting(server_end, st, ",".join([*fields, "0", "0", "0"]).encode())
        return client, server_end

    def test_players_with_the_same_plugins_in_any_order_are_connected(self):
        _, first = self.search(1, 2, {"Battle": "", "Mod": "1.0"})
        _, second = self.search(2, 1, {"Mod": "1.0", "Battle": ""})
        states = [self.server.clients[s].state for s in (first, second)]
        self.assertEqual([st.peer for st in states], [second, first])

    def test_players_with_different_plugins_are_both_refused_with_the_differences(self):
        first, _ = self.search(1, 2, {"Battle": "", "Cheats": "1.0", "Mod": "1.0"})
        second, _ = self.search(2, 1, {"Battle": "", "Extra": "", "Mod": ""})
        self.assertEqual(self.server.clients, {})
        self.assertEqual(
            first.recv(4096).decode(),
            "disconnect,different plugins,Only you have Cheats,Only the other trainer has Extra,"
            "Mod: you have version 1.0\\, they have unknown\n",
        )
        self.assertEqual(
            second.recv(4096).decode(),
            "disconnect,different plugins,Only the other trainer has Cheats,Only you have Extra,"
            "Mod: you have version unknown\\, they have 1.0\n",
        )


class PeerDisconnectTest(unittest.TestCase):
    """One player's connection fails while their peer's is waiting in the same pass of the loop."""

    def setUp(self):
        self.server = server_without_data()
        self.client, self.own = socket.socketpair()
        self.peer_client, self.peer = socket.socketpair()
        stream = cc.RandomStream(CountingRng())
        for s, peer in ((self.own, self.peer), (self.peer, self.own)):
            st = self.server.clients[s] = cc.State(("127.0.0.1", 0))
            st.state = cc.Connected(peer, stream)
            st.send_buffer = b"waiting\n"

    def tearDown(self):
        for s in (self.client, self.own, self.peer_client, self.peer):
            s.close()

    def loop_with(self, readable=(), writeable=(), errors=()):
        """Run one pass of the loop, with select returning these sockets."""
        with mock.patch.object(cc.select, "select", return_value=(readable, writeable, errors)):
            self.server.loop(None)

    def test_a_peer_waiting_to_be_read_is_skipped(self):
        self.client.close()
        self.loop_with(readable=[self.own, self.peer])
        self.assertEqual(self.server.clients, {})

    def test_a_peer_waiting_to_be_written_to_is_skipped(self):
        self.own.shutdown(socket.SHUT_WR)  # makes the send fail
        self.loop_with(writeable=[self.own, self.peer])
        self.assertEqual(self.server.clients, {})

    def test_a_peer_waiting_after_a_socket_error_is_skipped(self):
        self.loop_with(readable=[self.peer], writeable=[self.peer], errors=[self.own])
        self.assertEqual(self.server.clients, {})

    def test_a_connection_that_times_out_is_disconnected_with_its_peer(self):
        timed_out = mock.Mock()
        timed_out.recv.side_effect = TimeoutError("timed out")
        self.server.clients[timed_out] = self.server.clients.pop(self.own)
        peer_st = self.server.clients[self.peer]
        peer_st.state = peer_st.state._replace(peer=timed_out)
        self.loop_with(readable=[timed_out])
        self.assertEqual(self.server.clients, {})


if __name__ == "__main__":
    unittest.main()
