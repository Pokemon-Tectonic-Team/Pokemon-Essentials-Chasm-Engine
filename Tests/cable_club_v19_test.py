# Standalone tests for cable_club_v19.py's .rules file parser/compiler.
# Run with: python Tests/cable_club_v19_test.py

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import cable_club_v19 as cc

REPO_ROOT = os.path.join(os.path.dirname(__file__), "..")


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


class RuleFileParsingTest(unittest.TestCase):
    def test_singles_rules_has_no_battle_mode(self):
        data = cc.parse_rule_file(os.path.join(REPO_ROOT, "OnlinePresets", "singles.rules"))
        self.assertEqual(data["Name"], ["Restricted Singles"])
        rule = cc.compile_rule(data)
        self.assertEqual(rule[0], "Restricted Singles")
        self.assertEqual(rule[6], "")  # battle mode field, empty = unset

    def test_doubles_rules_has_a_battle_mode(self):
        data = cc.parse_rule_file(os.path.join(REPO_ROOT, "OnlinePresets", "doubles.rules"))
        rule = cc.compile_rule(data)
        self.assertEqual(rule[6], "double")

    def test_repeated_keys_accumulate_into_a_list(self):
        path = os.path.join(os.path.dirname(__file__), "_tmp_multi_rule_test.rules")
        with open(path, "w") as f:
            f.write(
                "[Light Cup]\n"
                "Description = Max level 50\n"
                "PartySize = 3,3\n"
                "PokemonRules = MaximumLevelRestriction,50\n"
                "PokemonRules = BannedSpeciesRestriction,MEWTWO,MEW\n"
                "PokemonRules = NoLegendaryRestriction\n"
            )
        try:
            data = cc.parse_rule_file(path)
            self.assertEqual(len(data["PokemonRules"]), 3)
        finally:
            os.remove(path)


class PartySizeTest(unittest.TestCase):
    def test_invalid_party_sizes_are_rejected(self):
        data = cc.parse_rule_file(os.path.join(REPO_ROOT, "OnlinePresets", "singles.rules"))
        for party_size in ["3", "a,3", "-1,3", "5,3", "0,0", "٣,٣"]:
            with self.subTest(party_size=party_size):
                data["PartySize"] = [party_size]
                with self.assertRaises(ValueError):
                    cc.compile_rule(data)


VALID_RULE_FILE = "[Light Cup]\nDescription = Max level 50\nPartySize = 3,3\n"


class RulesLoadingTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)

    def write(self, name, text):
        with open(os.path.join(self.tmp.name, name), "w") as f:
            f.write(text)

    def load(self, previous_rules=None):
        _, files = cc.find_changed_files(self.tmp.name, {})
        with self.assertLogs(level="ERROR") as logs:
            rules = cc.load_rules_files(self.tmp.name, files, previous_rules)
        return rules, logs.output

    def load_cleanly(self, previous_rules):
        _, files = cc.find_changed_files(self.tmp.name, {})
        with self.assertNoLogs(level="ERROR"):
            return cc.load_rules_files(self.tmp.name, files, previous_rules)

    def test_only_rules_files_are_loaded(self):
        self.write("cup.rules", VALID_RULE_FILE)
        self.write("cup.rules.bak", VALID_RULE_FILE)
        self.write(".cup.rules.swp", "binary junk")
        os.mkdir(os.path.join(self.tmp.name, "old.rules"))
        self.assertEqual(list(self.load_cleanly(None)), ["cup.rules"])

    def test_reload_replaces_an_edited_rule_and_drops_a_deleted_one(self):
        self.write("cup.rules", VALID_RULE_FILE)
        rules = self.load_cleanly({"cup.rules": ["previous"], "gone.rules": ["previous"]})
        self.assertEqual(list(rules), ["cup.rules"])
        self.assertEqual(rules["cup.rules"][0], "Light Cup")

    def test_malformed_files_are_skipped(self):
        self.write("good.rules", VALID_RULE_FILE)
        self.write("no_header.rules", "Description = x\nPartySize = 3,3\n")
        self.write("no_description.rules", "[A]\nPartySize = 3,3\n")
        self.write("no_party_size.rules", "[B]\nDescription = x\n")
        self.write("bad_clause.rules", VALID_RULE_FILE + "PokemonRules = ,50\n")
        rules, logs = self.load()
        self.assertEqual((list(rules), len(logs)), (["good.rules"], 4))

    def test_reload_keeps_the_previous_rule_of_a_broken_file(self):
        self.write("cup.rules", "[Cup]\nDescription = x\nPartySize = 3\n")
        rules, logs = self.load({"cup.rules": ["previous"]})
        self.assertEqual(rules, {"cup.rules": ["previous"]})
        self.assertIn("keeping its previous version", logs[0])


class ClauseEncodingTest(unittest.TestCase):
    def test_encode_rule_clause_with_int_arg(self):
        self.assertEqual(cc.encode_rule_clause("FixedLevelAdjustment,70"), "FixedLevelAdjustment;int;70")

    def test_encode_rule_clause_with_symbol_args(self):
        self.assertEqual(
            cc.encode_rule_clause("BannedSpeciesRestriction,MEWTWO,MEW"),
            "BannedSpeciesRestriction;sym;MEWTWO;sym;MEW",
        )

    def test_encode_rule_clause_with_no_args(self):
        self.assertEqual(cc.encode_rule_clause("NoLegendaryRestriction"), "NoLegendaryRestriction")

    def test_split_rule_fields_respects_quotes(self):
        self.assertEqual(cc.split_rule_fields('Foo,"a,b"'), ["Foo", '"a,b"'])

    def test_infer_rule_arg_types(self):
        self.assertEqual(cc.infer_rule_arg("70"), ("int", "70"))
        self.assertEqual(cc.infer_rule_arg("true"), ("bool", "true"))
        self.assertEqual(cc.infer_rule_arg('"hello"'), ("str", "hello"))
        self.assertEqual(cc.infer_rule_arg("MEWTWO"), ("sym", "MEWTWO"))

    def test_escaped_quote_does_not_end_a_quoted_field(self):
        self.assertEqual(cc.split_rule_fields('Foo,"a\\",b",C'), ["Foo", '"a\\",b"', "C"])
        self.assertEqual(cc.infer_rule_arg('"a\\",b\\\\"'), ("str", 'a",b\\'))

    def test_unterminated_quote_is_rejected(self):
        for clause in ['Foo,"a,b', 'Foo,"a\\"']:
            with self.subTest(clause=clause), self.assertRaises(ValueError):
                cc.split_rule_fields(clause)


class EscapeTest(unittest.TestCase):
    def test_unescape_rule_text(self):
        self.assertEqual(cc.unescape_rule_text('a\\\\b \\"c\\"'), 'a\\b "c"')
        self.assertEqual(cc.unescape_rule_text("plain"), "plain")

    def test_unknown_or_dangling_escapes_are_rejected(self):
        for text in ["a\\n", "a\\", "\\x"]:
            with self.subTest(text=text), self.assertRaises(ValueError):
                cc.unescape_rule_text(text)

    def test_name_and_description_escapes_are_read(self):
        data = cc.parse_rule_file(os.path.join(REPO_ROOT, "OnlinePresets", "singles.rules"))
        data["Name"] = ["A \\\\ B"]
        data["Description"] = ['say \\"hi\\"']
        rule = cc.compile_rule(data)
        self.assertEqual(rule[:2], ["A \\ B", 'say "hi"'])


if __name__ == "__main__":
    unittest.main()
