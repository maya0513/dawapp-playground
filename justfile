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
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog mooncakes/cli mooncakes/plugin mooncakes/realtime --target native
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog mooncakes/cli mooncakes/plugin mooncakes/realtime --target wasm
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog mooncakes/cli mooncakes/plugin mooncakes/realtime --target wasm-gc
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog mooncakes/cli mooncakes/plugin mooncakes/realtime --target js

test-native:
    moon test --target native

# From a clean build tree: stale trace sources from moved
# packages would otherwise pollute the report. Every
# library package is measured: ir, markup, convert, render,
# edit, adaptive, spatial, counterexamples, llm, catalog,
# cli, plugin and realtime. The wiring packages under
# mooncakes/cmd (daw_cli, plugin_cli, realtime_cli and
# bench_cli) are not measured; the libraries they wire up
# are. mooncakes/clap, mooncakes/vst3 and mooncakes/audio
# are native FFI glue over C and C++ and are verified
# against real plug-ins and devices by clap-verify,
# vst3-verify and rt-verify instead. mooncakes/tools holds
# Python scripts, not a MoonBit package.
coverage:
    moon clean
    moon test mooncakes/ir mooncakes/markup mooncakes/convert mooncakes/render mooncakes/edit mooncakes/adaptive mooncakes/spatial mooncakes/counterexamples mooncakes/llm mooncakes/catalog mooncakes/cli mooncakes/plugin mooncakes/realtime
    for p in ir markup convert render edit adaptive spatial counterexamples llm catalog cli plugin realtime; do \
      echo "coverage mooncakes/$p"; \
      out=$(moon coverage analyze -p mooncakes/$p); \
      echo "$out" | grep -E "fully covered|uncovered line" || true; \
      case "$out" in *"fully covered"*) ;; *) echo "$out"; exit 1;; esac; \
    done

info:
    moon info

info-check: info
    git diff --exit-code -- ':(glob)**/pkg.generated.mbti'

# Regenerate the markup test pieces from their sources
songs:
    python3 mooncakes/tools/gen_songs.py

# Fetch free sample libraries (not committed; see .gitignore)
fetch-samples:
    python3 mooncakes/tools/fetch_samples.py

# Fetch CLAP/VST3 plug-ins and VST3 SDK headers for layout
# checks (not committed; see .gitignore)
fetch-plugin:
    python3 mooncakes/tools/fetch_plugin.py

# Build the tuning probe (a minimal CLAP instrument that
# honours tuning note expressions) and measure it. The
# real instruments accept only the MIDI dialect and
# ignore pitch bend, so this is what exercises the
# CLAP-dialect tuning path end to end.
tuning-probe:
    cc -shared -fPIC -O2 -Wall -Wextra -o /tmp/tuning-probe.clap mooncakes/tools/tuning_probe_clap.c -lm
    moon run mooncakes/cmd/plugin_cli -- tuning /tmp/tuning-probe.clap

# Verify the CLAP host against real plug-ins: Nekobi
# (instrument) plays the test piece, Dragonfly Hall
# Reverb (effect) proves the state round trip. The tuning
# rows measure whether microtonal cents move the
# fundamental; Nekobi and Kars ignore them.
clap-verify: fetch-plugin tuning-probe
    DAW_CLAP_TEST_PLUGIN=.plugins/usr/lib/clap/DragonflyHallReverb.clap moon test mooncakes/clap --target native
    moon run mooncakes/cmd/plugin_cli -- verify .plugins/usr/lib/clap/Nekobi.clap songs/sakura/sakura.daw Melody outputs/sakura/sakura-nekobi.wav
    moon run mooncakes/cmd/plugin_cli -- verify .plugins/usr/lib/clap/DragonflyHallReverb.clap songs/sakura/sakura.daw Melody outputs/sakura/sakura-dragonfly.wav
    moon run mooncakes/cmd/plugin_cli -- tuning .plugins/usr/lib/clap/Nekobi.clap
    moon run mooncakes/cmd/plugin_cli -- tuning .plugins/usr/lib/clap/Kars.clap

# Verify the VST3 host against real plug-ins: Kars
# (instrument, single component) plays the test piece,
# Dragonfly Hall Reverb (effect, separate controller)
# proves the state round trip. Nekobi's VST3 build crashes
# on note-on in this host; see docs/findings.md.
vst3-verify: fetch-plugin
    DAW_VST3_TEST_PLUGIN=.plugins/usr/lib/vst3/DragonflyHallReverb.vst3 moon test mooncakes/vst3 --target native
    moon run mooncakes/cmd/plugin_cli -- verify .plugins/usr/lib/vst3/Kars.vst3 songs/sakura/sakura.daw Melody outputs/sakura/sakura-kars-vst3.wav
    moon run mooncakes/cmd/plugin_cli -- verify .plugins/usr/lib/vst3/DragonflyHallReverb.vst3 songs/sakura/sakura.daw Melody outputs/sakura/sakura-dragonfly-vst3.wav
    moon run mooncakes/cmd/plugin_cli -- tuning .plugins/usr/lib/vst3/Kars.vst3

# sampled cello when the samples have been fetched.
render:
    for s in sakura sakura-piano bwv269; do \
      mkdir -p outputs/$s; \
        python3 mooncakes/tools/render_sampled.py songs/$s/$s.daw outputs/$s/$s.wav; \
      else \
        moon run mooncakes/cmd/daw_cli -- render songs/$s/$s.daw outputs/$s/$s.wav; \
      fi; \
      moon run mooncakes/cmd/daw_cli -- export-midi songs/$s/$s.daw outputs/$s/$s.mid; \
      moon run mooncakes/cmd/daw_cli -- export-musicxml songs/$s/$s.daw outputs/$s/$s.xml; \
      moon run mooncakes/cmd/daw_cli -- export-dawproject songs/$s/$s.daw outputs/$s/$s.dawproject; \
    done

# Sharing renders (MP3 and waveform MP4) with ffmpeg
share: render
    for s in sakura sakura-piano bwv269; do \
      ffmpeg -y -v error -i outputs/$s/$s.wav -codec:a libmp3lame -q:a 3 outputs/$s/$s.mp3; \
      ffmpeg -y -v error -i outputs/$s/$s.wav -filter_complex "[0:a]showwavespic=s=1280x720:colors=0x888888,format=yuv420p[v]" -map "[v]" -map 0:a -c:v libx264 -c:a aac -shortest outputs/$s/$s.mp4; \
    done

# Verify real-time playback: device probe (silence only on
# the default device), streaming reverb against the offline
# reverb, capture on the null device (the microphone is
# never opened), delay compensation, scheduled and
# threaded edits while playing paced on the null device,
# paced CLAP/VST3 streaming, and block-time measurement
# across block sizes.
rt-verify: fetch-plugin
    moon run mooncakes/cmd/realtime_cli -- verify songs/sakura/sakura.daw .plugins/usr/lib/clap/Nekobi.clap .plugins/usr/lib/vst3/Kars.vst3 .plugins/usr/lib/clap/DragonflyHallReverb.clap .plugins/usr/lib/vst3/DragonflyHallReverb.vst3
    moon run mooncakes/cmd/realtime_cli -- measure songs/sakura/sakura.daw .plugins/usr/lib/clap/Nekobi.clap .plugins/usr/lib/vst3/Kars.vst3 .plugins/usr/lib/clap/DragonflyHallReverb.clap .plugins/usr/lib/vst3/DragonflyHallReverb.vst3

# Fetch MuseScore 3 (apt packages, not committed) and
# real CC0 scores from OpenScore (not committed)
fetch-musescore:
    python3 mooncakes/tools/fetch_musescore.py

fetch-scores:
    python3 mooncakes/tools/fetch_scores.py

# Verify MusicXML against MuseScore and real scores:
# MuseScore-exported MusicXML in, our MusicXML out to
# PDF/MIDI in MuseScore, note-for-note round trips
musicxml-verify:
    python3 mooncakes/tools/musicxml_verify.py

# Verify DAWproject reading with deflated ZIP entries:
# our stored export recompressed the way other DAWs
# write it, with and without data descriptors
dawproject-verify:
    python3 mooncakes/tools/dawproject_verify.py

# Formal proof of the small core (Lean 4, pinned in
# proofs/lean-toolchain, fetched by elan; not in ci)
proof:
    cd proofs && elan run leanprover/lean4:v4.36.0 lean Dawapp.lean

# Performance measurement on generated large projects
# (release build; not in ci). The large argument
# measures 128,000 and 256,000 notes instead.
bench *args:
    moon build mooncakes/cmd/bench_cli --target native --release
    _build/native/release/build/mooncakes/cmd/bench_cli/bench_cli.exe {{args}}

catalog:
    moon run mooncakes/cmd/daw_cli -- catalog

counterexamples:
    moon run mooncakes/cmd/daw_cli -- counterexamples

ci: fmt-check check test test-native info-check

release-check: ci coverage render
