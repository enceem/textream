# German sound feasibility study

This isolated Python experiment never runs inside Textream. It classifies the single target sound of a short word from local CTC output. It accepts /ç/, /x/ or /χ/, /ʃ/ and /tʃ/. It returns an unscored retry for silence, ambiguous targets or a peak below 0.65. The threshold is experimental and has no clinical meaning.

## Reproduction

Use a scratch directory outside the checkout for all model files, recordings and results. Set PROBE to the absolute path of this directory in the checkout. Use Python 3.12 in a virtual environment with torch 2.8.0, transformers 4.56.2 and numpy 2.2.6. Obtain config.json, vocab.json and pytorch_model.bin from the [pinned model revision](https://huggingface.co/facebook/wav2vec2-lv-60-espeak-cv-ft/tree/ae45363bf3413b374fecd9dc8bc1df0e24c3b7f4) in a local model directory. The script verifies the weight digest before loading.

```sh
python -m unittest discover -s "$PROBE"
python "$PROBE/fixtures.py"
HF_HUB_OFFLINE=1 python "$PROBE/phonemes.py" model samples.csv > results.jsonl
```

The fixture generator requires macOS with German voices Anna, Eddy and Flo installed. In the initial 36 synthetic trials, 3 matched, 3 disagreed and 30 were uncertain. Automatic pronunciation points remain disabled.

## Human validation still required

Collect consented local recordings from multiple speakers per region, including Swiss Standard German. Use isolated words, correct renditions, deliberate substitutions and noisy attempts. Keep independent human labels for actual pronunciation, speaker and intended word. Use separate development and held-out speakers. Supply a UTF-8 CSV with file,speaker,word,accepted columns. Paths are relative to the CSV. Audio must be mono PCM16 at 16 kHz, at most ten seconds. Use pipe-separated acceptable targets such as ich|ach only where justified by the pronunciation profile.

Compare the returned target with the annotated sound, report the confusion matrix, false awards, false rejections and retry rate by region and noise level. Verify that substitutions are rejected even when the transcript matches. Agree on release thresholds before a held-out evaluation. Never commit personal recordings or derived transcripts.
