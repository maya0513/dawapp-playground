# dawapp-playground task bundle. The substance of every gate is
# a moon subcommand (or ffmpeg for the sharing renders); just
# only ties them together.

# Type-check everything, treating warnings as errors
check:
    moon check --deny-warn --target all

# Format all sources
fmt:
    moon fmt

# Check formatting without changing files
fmt-check:
    moon fmt --check

# Run the library tests on every target (the cmd/* packages
# are native-only and run under `test-native`)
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

# Render the Sakura test piece with every implementation
# (WAV + MIDI + MusicXML into outputs/sakura/, one file
# set per implementation)
render:
    moon run cmd/timeline_cli -- songs/sakura/timeline.json outputs/sakura
    moon run cmd/tracker_cli -- songs/sakura/tracker.txt outputs/sakura
    moon run cmd/score_cli -- songs/sakura/score.json outputs/sakura
    moon run cmd/pattern_cli -- songs/sakura/pattern.json outputs/sakura
    moon run cmd/graph_cli -- songs/sakura/graph.json outputs/sakura
    moon run cmd/generative_cli -- songs/sakura/generative.json outputs/sakura
    moon run cmd/timeline_cli -- songs/sakura/timeline-rit.json outputs/sakura

# Render the other test pieces (timeline and score ports).
# so its renders are not kept in outputs/ (see
# with the CLIs if needed; the outputs are git-ignored.
render-pieces:
    moon run cmd/timeline_cli -- songs/sakura-piano/timeline.json outputs/sakura-piano
    moon run cmd/score_cli -- songs/sakura-piano/score.json outputs/sakura-piano
    moon run cmd/timeline_cli -- songs/bwv269/timeline.json outputs/bwv269
    moon run cmd/score_cli -- songs/bwv269/score.json outputs/bwv269

# Worked example for the editing operations: vary one placement
# of the timeline Sakura, transpose the copy, humanize
edit-example:
    mkdir -p outputs/edited
    moon run cmd/edit_cli -- songs/sakura/timeline.json outputs/edited/sakura-edited.json outputs/edited

# Sharing renders (MP3 for SoundCloud, waveform MP4 for
# YouTube/Instagram) from the Sakura WAV files. ffmpeg is used
# only here, as a shell tool; it is not a MoonBit dependency.
share: render
    for d in timeline tracker score pattern graph generative; do \
      ffmpeg -y -v error -i outputs/sakura/$d.wav -codec:a libmp3lame -q:a 3 outputs/sakura/$d.mp3; \
      ffmpeg -y -v error -i outputs/sakura/$d.wav -filter_complex "[0:a]showwavespic=s=1280x720:colors=0x888888,format=yuv420p[v]" -map "[v]" -map 0:a -c:v libx264 -c:a aac -shortest outputs/sakura/$d.mp4; \
    done

# Everything CI runs
ci: fmt-check check test test-native info-check

# Full local gate: CI plus coverage plus all renders
release-check: ci coverage share render-pieces edit-example
