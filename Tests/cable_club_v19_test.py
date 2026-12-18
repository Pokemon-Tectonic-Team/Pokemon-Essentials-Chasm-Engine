# Standalone tests for cable_club_v19.py.
# Run with: python Tests/cable_club_v19_test.py

import os
import socket
import sys
import tempfile
import unittest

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


class RulesLoadingTest(unittest.TestCase):
    # The fields go to the client as they are, so they follow CableClub.parse_battle_rule's order.
    def test_the_presets_load_in_the_wire_order(self):
        _, files = cc.find_changed_files(PRESETS_DIR, {})
        rules = {rule[0]: rule[1:] for rule in cc.load_rules_files(PRESETS_DIR, files)}
        expected = {
            "Restricted Singles": [
                *("Single battle w/ no legendaries @ Lv 70", "30", "1", "6", "FixedLevelAdjustment;int;70"),
                *("0", "1", "NoLegendaryRestriction", "0", "0"),
            ],
            "Restricted Doubles": [
                *("Double battle w/ one legendary @ Lv 70", "30", "1", "6", "FixedLevelAdjustment;int;70"),
                *("1", "DoubleBattle", "0", "0", "1", "RestrictedLegendsRestriction;int;1"),
            ],
        }
        self.assertEqual(rules, expected)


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


class ServerReceiveTest(unittest.TestCase):
    def setUp(self):
        with tempfile.TemporaryDirectory() as pbs_dir:
            for name in (*PartyValidationTest.PBS_FILES, "pokemon_server"):
                with open(os.path.join(pbs_dir, f"{name}.txt"), "w", encoding="utf-8") as f:
                    f.write("")
            self.server = cc.Server("127.0.0.1", 0, pbs_dir, os.path.join(pbs_dir, "no_rules"))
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


if __name__ == "__main__":
    unittest.main()
