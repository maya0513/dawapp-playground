# dawapp-playground task bundle. The substance of every gate is
# a moon subcommand (or ffmpeg for the sharing renders); just
# only ties them together, as in audio.mbt / music.mbt.

# Type-check everything, treating warnings as errors
check:
    moon check --deny-warn --target all

# Format all sources
fmt:
    moon fmt

# Check formatting without changing files
fmt-check:
    moon fmt --check

# Run all tests on every target (library packages; the cmd/*
# packages are native-only and run under `test-native`)
test:
    moon test timeline tracker score pattern graph generative --target native
    moon test timeline tracker score pattern graph generative --target wasm
    moon test timeline tracker score pattern graph generative --target wasm-gc
    moon test timeline tracker score pattern graph generative --target js

# Run every test on native, including the CLI packages
test-native:
    moon test --target native

# Coverage for the six library packages plus all seven CLIs
# (their injectable run() functions; the thin main.mbt entry
# points stay uncovered by design, see README.md).
coverage:
    moon coverage clean
    moon test timeline tracker score pattern graph generative cmd/timeline_cli cmd/tracker_cli cmd/score_cli cmd/pattern_cli cmd/graph_cli cmd/generative_cli cmd/edit_cli
    moon coverage analyze

# Regenerate package interface files
info:
    moon info

# Verify the generated interface files are unchanged
info-check: info
    git diff --exit-code -- ':(glob)**/pkg.generated.mbti'

# Render the Sakura test song with every implementation
render:
    moon run cmd/timeline_cli -- songs/timeline/sakura.json outputs/timeline
    moon run cmd/tracker_cli -- songs/tracker/sakura.txt outputs/tracker
    moon run cmd/score_cli -- songs/score/sakura.json outputs/score
    moon run cmd/pattern_cli -- songs/pattern/sakura.json outputs/pattern
    moon run cmd/graph_cli -- songs/graph/sakura.json outputs/graph
    moon run cmd/generative_cli -- songs/generative/sakura.json outputs/generative

# Sharing renders (MP3 for SoundCloud, waveform MP4 for
# YouTube/Instagram) from the WAV files. ffmpeg is used only
# here, as a shell tool; it is not a MoonBit dependency.
share: render
    for d in timeline tracker score pattern graph generative; do \
      ffmpeg -y -v error -i outputs/$d/sakura.wav -codec:a libmp3lame -q:a 3 outputs/$d/sakura.mp3; \
      ffmpeg -y -v error -i outputs/$d/sakura.wav -filter_complex "[0:a]showwavespic=s=1280x720:colors=0x888888,format=yuv420p[v]" -map "[v]" -map 0:a -c:v libx264 -c:a aac -shortest outputs/$d/sakura.mp4; \
    done

# Everything CI runs
ci: fmt-check check test test-native info-check

# Full local gate: CI plus coverage plus all renders
release-check: ci coverage share


# Render the Phase 2 stress-test pieces (timeline and score ports)
render-phase2:
    moon run cmd/timeline_cli -- songs/timeline/sakura-piano.json outputs/timeline
    moon run cmd/score_cli -- songs/score/sakura-piano.json outputs/score
    moon run cmd/timeline_cli -- songs/timeline/bwv269.json outputs/timeline
    moon run cmd/score_cli -- songs/score/bwv269.json outputs/score

# Phase 2 worked example: edit the timeline Sakura with the
# editing operations (vary + transpose the copy + humanize)
edit-example:
    mkdir -p outputs/edited
    moon run cmd/edit_cli -- songs/timeline/sakura.json outputs/edited/sakura-edited.json outputs/edited
