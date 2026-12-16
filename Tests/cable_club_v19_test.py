# Standalone tests for cable_club_v19.py.
# Run with: python Tests/cable_club_v19_test.py

import os
import sys
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import cable_club_v19 as cc

PRESETS_DIR = os.path.join(os.path.dirname(__file__), "..", "OnlinePresets")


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


if __name__ == "__main__":
    unittest.main()
