# LLM operability

Three subjects with fresh context received only the markup
documentation and a short example. Each composed a piece of
exactly 16 beats with at least two tracks, and edited an
existing piece by raising its last note a whole tone. The
scorer in the `llm` package checked the results
mechanically. Raw attempts are in
[llm-operability/attempts](llm-operability/attempts).

| Subject | Compose | Notes | Edit | Edit diff lines |
| --- | --- | --- | --- | --- |
| 1 | ok, 16 beats, 0 diagnostics | 18 | ok | 2 |
| 2 | ok, 16 beats, 0 diagnostics | 15 | ok | 2 |
| 3 | ok, 16 beats, 0 diagnostics | 16 | ok | 2 |

All three composed a valid 16-beat piece on the first try
and made the edit as a one-line change. The notation's
absolute beat positions make "the last note" unambiguous:
it is the note with the latest `at=`, and the scorer checks
exactly that.

One real finding: subject 1 declared all three tracks
first and then wrote the notes grouped by part. In this
notation a `track` statement is modal, so those bass and
pad notes all landed on the last declared track. The piece
still parses and scores, but it would not sound as intended.
A per-note `track=` attribute exists; the documentation
given to subjects did not mention it, and the modal default
invites exactly this mistake. Either the documentation
should show notes grouped under their track statements, or
the notation should require `track=` on every note.

Limits: three subjects, one model family, tasks chosen by
the experimenter. This measures whether the notation is
writable from its documentation, not whether the music is
good.
