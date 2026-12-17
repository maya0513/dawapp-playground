# dawapp-playground task bundle. The substance of every gate
# is a moon subcommand; just only ties them together.

check:
    moon check --deny-warn --target all

fmt:
    moon fmt

fmt-check:
    moon fmt --check

# Library tests on every target (the CLI is native-only)
test:
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog --target native
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog --target wasm
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog --target wasm-gc
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog --target js

test-native:
    moon test --target native

coverage:
    moon coverage clean
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog mooncakes/cmd/daw_cli
    moon coverage analyze

info:
    moon info

info-check: info
    git diff --exit-code -- ':(glob)**/pkg.generated.mbti'

# Regenerate the markup test pieces from their sources
songs:
    python3 mooncakes/tools/gen_songs.py

# Render and export every test piece
render:
    mkdir -p outputs
    for s in sakura sakura-piano bwv269; do \
      moon run mooncakes/cmd/daw_cli -- render songs/$s/$s.daw outputs/$s.wav; \
      moon run mooncakes/cmd/daw_cli -- export-midi songs/$s/$s.daw outputs/$s.mid; \
      moon run mooncakes/cmd/daw_cli -- export-musicxml songs/$s/$s.daw outputs/$s.xml; \
    done

# Sharing renders (MP3 and waveform MP4) with ffmpeg
share: render
    for s in sakura sakura-piano bwv269; do \
      ffmpeg -y -v error -i outputs/$s.wav -codec:a libmp3lame -q:a 3 outputs/$s.mp3; \
      ffmpeg -y -v error -i outputs/$s.wav -filter_complex "[0:a]showwavespic=s=1280x720:colors=0x888888,format=yuv420p[v]" -map "[v]" -map 0:a -c:v libx264 -c:a aac -shortest outputs/$s.mp4; \
    done

catalog:
    moon run mooncakes/cmd/daw_cli -- catalog

counterexamples:
    moon run mooncakes/cmd/daw_cli -- counterexamples

ci: fmt-check check test test-native info-check

release-check: ci coverage render
