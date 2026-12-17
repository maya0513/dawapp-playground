# dawapp-playground

Headless DAW experiments in MoonBit, built around one
internal representation: a graph of entities spread over
eleven planes (document, symbolic, body, performance, sound,
spatial, structure, process, text/voice, presentation,
annotation), with six registries, typed choices, opaque
payloads and exact rational beat time.

The aim is a representation that keeps as much musical
expression as possible. Compatibility with existing formats
is handled by converters at the edge, each returning a loss
report that names what was preserved, transformed and
dropped. Nothing about a converter feeds back into the
model.

## Experiments

| Package | What it tests |
| --- | --- |
| `ir` | The eleven-plane model, registries, lint diagnostics, and the 82-item expression catalog with measured coverage |
| `markup` | A line-based notation for the model, its parser, diagnostics and round trip |
| `convert` | SMF and MusicXML import/export with loss reports |
| `render` | Pleasant synthesized voices (plucked string, piano, pad, bass, flute), reverb, stereo mix, WAV out |
| `edit` | Editing operations as pure functions, with property tests |
| `adaptive` | Adaptive music state machines and pattern functions |
| `spatial` | Sound objects, trajectories, stereo rendering cues |
| `counterexamples` | Nineteen cases that break simpler models, each constructed in the model |
| `llm` | A mechanical scorer for markup written by a language model |
| `cmd/daw_cli` | The command line interface |

## Test pieces

`songs/` holds the test pieces as markup, with their sources
in `songs/*/source/`. Sakura is arranged with pad, bass and
piano; the others are converted from their source MIDI
files by `tools/gen_songs.py`. Renders and exports land in
`outputs/` as WAV, MIDI and MusicXML.

## Running

```sh
just ci          # format, check all targets, tests, interfaces
just render      # render and export every test piece
just catalog     # the 82-item catalog with coverage
just counterexamples
moon run cmd/daw_cli -- lint songs/sakura/sakura.daw
moon run cmd/daw_cli -- render songs/sakura/sakura.daw out.wav
```

Dependencies are `moonbitlang/x`, `maya0513/audio` and
`maya0513/music`. Libraries build for every target; the CLI
is native. ffmpeg is used only by the `share` recipe.

## Findings

See [docs/findings.md](docs/findings.md) for what the
experiments showed, [docs/markup.md](docs/markup.md) for
the notation, and [docs/llm-operability.md](docs/llm-operability.md)
for the language-model experiment.
