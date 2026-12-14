import unittest

from phonemes import target_sound


class TargetSoundTests(unittest.TestCase):
    def test_affricate(self):
        for sequence in [[("t", .7), ("ʃ", .9)], [("tʃ", .8)]]:
            self.assertEqual(target_sound(sequence), "tsch")

    def test_uncertainty(self):
        for sequence in [[], [("t", .3), ("ʃ", .9)], [("ç", .6)], [("ç", .9), ("x", .9)]]:
            self.assertEqual(target_sound(sequence), "uncertain")

    def test_contrasts(self):
        for symbol, target in [("ʃ", "sch"), ("ç", "ich"), ("x", "ach"), ("χ", "ach")]:
            self.assertEqual(target_sound([("i", .95), (symbol, .92)]), target)
