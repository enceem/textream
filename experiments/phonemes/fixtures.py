"""Generate only synthetic German test words with macOS system voices."""
import csv
from pathlib import Path
import subprocess

VOICES = ["Anna", "Eddy (Deutsch (Deutschland))", "Flo (Deutsch (Deutschland))"]
LABELS = {
    "Licht": "ich", "Bach": "ach", "Fisch": "sch", "Deutsch": "tsch",
    "Kirche": "ich", "Kirsche": "sch", "Tasche": "sch", "klatschen": "tsch",
    "Küche": "ich", "Tschüss": "tsch", "Buch": "ach", "schön": "sch",
}


def main():
    folder = Path("samples")
    folder.mkdir(exist_ok=True)
    with open("samples.csv", "w", encoding="utf-8", newline="") as output:
        writer = csv.writer(output)
        writer.writerow(["file", "speaker", "word", "accepted"])
        for voice in VOICES:
            speaker = voice.split()[0]
            for word, sound in LABELS.items():
                path = folder / f"{speaker}-{word}.wav"
                subprocess.run(["say", "-v", voice, "-o", str(path), "--file-format=WAVE",
                                "--data-format=LEI16@16000", word], check=True)
                writer.writerow([path, speaker, word, sound])


if __name__ == "__main__":
    main()
