/-!
# dawapp-playground: a small proved core

These definitions mirror, line for line where it matters,
three pieces of the MoonBit implementation:

* `classify` in `mooncakes/catalog/catalog.mbt`, the whole
  judgment behind the 82-item catalog;
* `transpose` in `mooncakes/edit/edit.mbt`, which shifts
  the sounding pitch and respells with sharps;
* `ticks_of` in `mooncakes/convert/musicxml.mbt`, which
  rounds a rational beat time to the MusicXML divisions
  grid.

What is proved is stated at each theorem. What is not
proved: that the MoonBit code is this code (the mirror is
by hand, checked by reading), that probe predicates mean
what they claim, that markup or MusicXML round trips hold
in general, and anything about rendering, plugins or
real-time playback. The catalog counts, the round trips on
real scores and the playback margins are measurements,
not theorems.
-/

namespace Dawapp

/-! ## The catalog judgment -/

inductive Representation where
  | typedRepr
  | genericRepr
  | opaqueRepr
deriving DecidableEq, Repr

inductive Verdict where
  | typedVerdict
  | partialVerdict
  | preservedOnly
  | missingVerdict
deriving DecidableEq, Repr

structure Outcome where
  built : Bool
  roundtrip : Bool
  edited : Bool
  exported : Bool
  interpreted : Bool
deriving DecidableEq, Repr

/-- Mirror of `classify` in `catalog.mbt`. -/
def classify (repr : Representation) (outcome : Outcome) : Verdict :=
  if !outcome.built then
    .missingVerdict
  else if repr = Representation.typedRepr && outcome.roundtrip && outcome.edited &&
      outcome.exported && outcome.interpreted then
    .typedVerdict
  else if repr ≠ Representation.typedRepr && outcome.roundtrip && !outcome.exported &&
      !outcome.interpreted then
    .preservedOnly
  else if !outcome.roundtrip && !outcome.exported && !outcome.interpreted then
    .missingVerdict
  else
    .partialVerdict

/-- A typed verdict only comes from a typed representation
whose every stage preserved the meaning. There is no path
to `typed` that skips a stage. -/
theorem typed_sound {repr : Representation} {outcome : Outcome}
    (h : classify repr outcome = .typedVerdict) :
    repr = Representation.typedRepr ∧ outcome.built = true ∧ outcome.roundtrip = true ∧
      outcome.edited = true ∧ outcome.exported = true ∧
      outcome.interpreted = true := by
  obtain ⟨b, r, e, x, i⟩ := outcome
  cases repr <;> cases b <;> cases r <;> cases e <;> cases x <;> cases i <;>
    simp [classify] at h ⊢

/-- A preserved-only verdict means storage without handling:
it round-trips, and neither export nor interpretation
passed. -/
theorem preservedOnly_sound {repr : Representation} {outcome : Outcome}
    (h : classify repr outcome = .preservedOnly) :
    repr ≠ Representation.typedRepr ∧ outcome.built = true ∧ outcome.roundtrip = true ∧
      outcome.exported = false ∧ outcome.interpreted = false := by
  obtain ⟨b, r, e, x, i⟩ := outcome
  cases repr <;> cases b <;> cases r <;> cases e <;> cases x <;> cases i <;>
    simp [classify] at h ⊢

/-- What cannot be built is missing, whatever else holds. -/
theorem missing_of_not_built {repr : Representation} {outcome : Outcome}
    (h : outcome.built = false) :
    classify repr outcome = .missingVerdict := by
  obtain ⟨b, r, e, x, i⟩ := outcome
  cases repr <;> cases b <;> cases r <;> cases e <;> cases x <;> cases i <;>
    simp [classify] at h ⊢

/-- What is built and round-trips is never missing: the
generic entity mechanism really does preserve it. This is
why the catalog can report `missing 0` without that being
a claim about understanding. -/
theorem not_missing_of_built_roundtrip {repr : Representation}
    {outcome : Outcome}
    (hb : outcome.built = true) (hr : outcome.roundtrip = true) :
    classify repr outcome ≠ .missingVerdict := by
  obtain ⟨b, r, e, x, i⟩ := outcome
  cases repr <;> cases b <;> cases r <;> cases e <;> cases x <;> cases i <;>
    simp [classify] at hb hr ⊢

/-- Partial is exactly the remainder: built, not typed,
not preserved-only, not missing. -/
theorem partial_iff {repr : Representation} {outcome : Outcome} :
    classify repr outcome = .partialVerdict ↔
      outcome.built = true ∧
      ¬ (repr = Representation.typedRepr ∧ outcome.roundtrip = true ∧ outcome.edited = true ∧
        outcome.exported = true ∧ outcome.interpreted = true) ∧
      ¬ (repr ≠ Representation.typedRepr ∧ outcome.roundtrip = true ∧
        outcome.exported = false ∧ outcome.interpreted = false) ∧
      ¬ (outcome.roundtrip = false ∧ outcome.exported = false ∧
        outcome.interpreted = false) := by
  obtain ⟨b, r, e, x, i⟩ := outcome
  cases repr <;> cases b <;> cases r <;> cases e <;> cases x <;> cases i <;>
    simp [classify]

/-! ## Transpose: sounding pitch is invertible, spelling is not -/

structure Note where
  midi : Int
  spelled : String
  start : Rat
  duration : Rat
  lyric : String
deriving DecidableEq, Repr

/-- Sharp respelling, as in `spelled_of` in `edit.mbt`. -/
def spelledOf (midi : Int) : String :=
  let name := match midi % 12 with
    | 0 => "C"
    | 1 => "C#"
    | 2 => "D"
    | 3 => "D#"
    | 4 => "E"
    | 5 => "F"
    | 6 => "F#"
    | 7 => "G"
    | 8 => "G#"
    | 9 => "A"
    | 10 => "A#"
    | _ => "B"
  name ++ toString (midi / 12 - 1)

/-- Mirror of `transpose` in `edit.mbt`, one note at a time. -/
def transpose (semitones : Int) (note : Note) : Note :=
  { note with
    midi := note.midi + semitones
    spelled := spelledOf (note.midi + semitones) }

/-- Transposing back restores the sounding pitch exactly,
for every note and every interval. -/
theorem transpose_transpose_midi (n : Int) (note : Note) :
    (transpose (-n) (transpose n note)).midi = note.midi := by
  simp [transpose]
  omega

/-- Transpose touches nothing but pitch and spelling:
start, duration and lyric are preserved exactly. -/
theorem transpose_preserves_timing (n : Int) (note : Note) :
    (transpose n note).start = note.start ∧
      (transpose n note).duration = note.duration ∧
      (transpose n note).lyric = note.lyric := by
  simp [transpose]

/-- Spelling is not restored, even by transposing by zero:
a flat spelling is respelled with sharps. This is the
documented loss in `edit.mbt`; a real editor asks for the
interval quality. -/
theorem transpose_spelling_not_restored :
    (transpose 0 ⟨61, "Db4", 0, 1, ""⟩).spelled ≠ "Db4" := by
  decide

/-! ## Rational beat time and the divisions grid -/

/-- Exact rational beats: adding then subtracting a
duration returns the original position, with no drift.
This is the arithmetic the internal representation uses
for tuplets and swing. -/
theorem beat_add_sub (a b : Rat) : (a + b) - b = a :=
  Rat.add_sub_cancel

/-- Three triplet eighths make one beat, exactly. -/
theorem triplet_sum :
    Rat.divInt 1 3 + Rat.divInt 1 3 + Rat.divInt 1 3 = 1 := by
  simp [Rat.divInt_add_divInt, Rat.divInt_self']

/-- Mirror of `ticks_of` in `musicxml.mbt` for a beat time
given as numerator and denominator: round to the nearest
tick on a grid of `divisions` ticks per beat. -/
def ticksOf (divisions num den : Int) : Int :=
  (2 * num * divisions + den) / (2 * den)

/-- When the denominator divides the divisions grid, the
rounding is exact: `den * ticks = num * divisions`, so
the tick count represents the beat time with no error.
The exporter chooses divisions as a common multiple of
the denominators in the score (capped at 20160), which is
what makes written durations exact in the common case;
off-grid times are the ones named in the loss report. -/
theorem ticksOf_exact {divisions num den : Int}
    (hden : 0 < den) (hdvd : den ∣ divisions) :
    den * ticksOf divisions num den = num * divisions := by
  obtain ⟨k, hk⟩ := hdvd
  unfold ticksOf
  rw [hk]
  have h : (2 * num * (den * k) + den) / (2 * den) = num * k := by
    have hnum : 2 * num * (den * k) + den = den + (2 * den) * (num * k) := by
      ac_rfl
    rw [hnum, Int.add_mul_ediv_left _ _ (by omega : (2 : Int) * den ≠ 0)]
    have hhalf : den / (2 * den) = 0 :=
      Int.ediv_eq_zero_of_lt (by omega) (by omega)
    rw [hhalf, Int.zero_add]
  rw [h]
  simp [Int.mul_left_comm]

end Dawapp
