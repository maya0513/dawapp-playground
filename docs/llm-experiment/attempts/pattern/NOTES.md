Task A: Wrote phrase.json at 120 BPM with Melody (triangle) and Bass (square), 4 bars each; melody uses only C, G, Am and F chord tones in turn (one chord per bar), bass plays root/fifth half notes.
Task B: Copied sakura.json to sakura-edited.json and edited only the copy; I took "last phrase" to mean the melody's last bar (bar 14).
Task B edit: Transposed bar 14 up +2 semitones (e5->f#5, d5->e5, bb4->c5, a4->b4), then set the final pitched note - that last melody note - to A4, so the bar is now "f#5 e5 c5@2 a4@4"; all other bars and the Bass track are unchanged.
Confusion: The format has no key-signature or time-signature field, so C major / 4/4 could only be implied by the notes and by weights summing to 8 per bar, not stated explicitly.
Confusion: Durations are purely relative weights (@n) with a separate repeat operator (*n), so an absolute length such as a quarter note cannot be written directly.
