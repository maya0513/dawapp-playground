# Findings

## The model

Eleven planes as a graph, rather than a stack of layers,
holds up against the counterexample cases: fixed media
(sound is the work), graphic scores (presentation is the
intent), live coding (the pattern function is the work) and
transcription (performance is the source) all place cleanly
because no plane is defined as derived from another.

Notes are the one typed entity. Everything else is a generic
entity with ordered attributes, which makes unknown kinds a
normal case instead of an error: they parse, round-trip and
lint like everything else. The cost is that most planes have
no typed structure yet, so the model can hold a dance cue or
a modular patch without understanding it. That is the
extension mechanism working as intended, and also its limit.

Spelling and sounding pitch as separate fields pay off
immediately: Bb4 with +25 cents, a maqam quarter tone and a
31-EDO note are all ordinary notes. Converters are where
the two collapse, and the loss report says so.

Exact rational beat time makes tuplets, swing ratios and
colotomic cycles exact, and tempo integration is a pure
function of the tempo map. Seconds are always derived.

## Coverage

The 82-item catalog is in the `ir` package; run
`just catalog` for the current counts. Items rated partial
are represented with loss of detail (pitch curves as
attributes, spatial trajectories as points). Items rated
opaque-only are preserved without interpretation (plugin
state, rights metadata, provenance). Nothing in the catalog
is missing entirely, which says more about the generic
entity mechanism than about musical understanding: holding
a thing and understanding it are different levels, and the
catalog measures holding.

## Converters

SMF and MusicXML export both work and both lose the same
things: every plane except performance or notation,
choices, registries and opaque payloads. The loss report
makes that a printed fact per conversion instead of a
surprise. MusicXML import is subset-grade: it reads what
the exporter writes and simple scores like it, flattening
parts into one track.

## Rendering

Pleasant voices are mostly envelope and spectrum choices,
not model choices: a softened Karplus-Strong excitation, an
additive piano with inharmonic partials and two-stage
decay, detuned pad layers through a slow lowpass, and a
Schroeder reverb. The same Sakura melody that sounded like
a bench test with raw oscillators sounds like an arrangement
with these voices and a pad/bass/piano accompaniment.

Rendering is the slow part in a debug build. Voice caching
by instrument, pitch and duration bucket helps a lot on
piano pieces with many repeated notes.

## Editing and properties

Transpose, quantize, humanize, split and choice-fixing are
all pure functions, and the properties that matter are
checkable: transpose inverts, quantize error is bounded by
half a grid step, humanize is deterministic and bounded,
splitting conserves duration and leaves derivation links.
Transpose respells with sharps because semitones alone do
not determine spelling; an editor that asks for interval
quality would keep it.

## Adaptive and spatial

Adaptive music as a state machine over segments, with
quantized transitions and intensity thresholds, is small
and inspectable. Pattern functions (Euclidean rhythms,
transpose every n-th cycle) compose the way live-coding
systems do. Spatial objects with trajectories render to
stereo with distance, azimuth and delay cues; the scene
stays separate from the rendering, so a different site
could render the same scene differently.

## Limits

- Most planes are untyped. The model holds them; it does
  not yet reason about them.
- MusicXML import is a subset reader.
- The catalog measures representation, not understanding,
  and its ratings are self-assessed against this code.
- No real-time playback, no plugin hosting, no GUI. The
  experiments are headless by design.
