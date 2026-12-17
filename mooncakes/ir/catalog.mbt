///|
/// The 82-item expression catalog in 14 groups, with the
/// coverage this implementation actually achieves, measured
/// by the tests in this package: Native means a typed or
/// first-class representation, Partial means represented
/// with loss of detail, OpaqueOnly means preserved without
/// interpretation, Missing means not represented.

///|
#derive(Eq, Debug)
pub(all) enum Coverage {
  Native
  Partial
  OpaqueOnly
  Missing
}

///|
pub fn Coverage::name(self : Coverage) -> String {
  match self {
    Native => "native"
    Partial => "partial"
    OpaqueOnly => "opaque-only"
    Missing => "missing"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Feature {
  group : String
  name : String
  coverage : Coverage
}

///|
pub fn catalog() -> Array[Feature] {
  [
    { group: "Pitch", name: "spelled pitch", coverage: Native, },
    { group: "Pitch", name: "sounding pitch", coverage: Native, },
    { group: "Pitch", name: "microtonal deviation", coverage: Native, },
    { group: "Pitch", name: "tuning system", coverage: Native, },
    { group: "Pitch", name: "pitch bend curve", coverage: Partial, },
    { group: "Pitch", name: "vibrato", coverage: Partial, },
    { group: "Pitch", name: "glissando/portamento", coverage: Partial, },
    { group: "Time", name: "beat position", coverage: Native, },
    { group: "Time", name: "written duration", coverage: Native, },
    { group: "Time", name: "tempo map", coverage: Native, },
    { group: "Time", name: "meter map", coverage: Native, },
    { group: "Time", name: "tuplets", coverage: Native, },
    { group: "Time", name: "grace notes", coverage: Native, },
    { group: "Time", name: "swing/groove", coverage: Partial, },
    { group: "Time", name: "fermata and pauses", coverage: Partial, },
    { group: "Time", name: "microtiming", coverage: Partial, },
    { group: "Time", name: "free/aleatoric timing", coverage: Native, },
    { group: "Articulation and dynamics", name: "velocity", coverage: Native, },
    {
      group: "Articulation and dynamics",
      name: "articulation marks",
      coverage: Native,
    },
    {
      group: "Articulation and dynamics",
      name: "dynamics marks",
      coverage: Native,
    },
    { group: "Articulation and dynamics", name: "hairpins", coverage: Partial, },
    { group: "Articulation and dynamics", name: "pedal", coverage: Native, },
    {
      group: "Articulation and dynamics",
      name: "bowing/fingering/position",
      coverage: Native,
    },
    {
      group: "Articulation and dynamics",
      name: "extended techniques",
      coverage: Partial,
    },
    {
      group: "Timbre and audio",
      name: "instrument identity",
      coverage: Native,
    },
    {
      group: "Timbre and audio",
      name: "synthesis parameters",
      coverage: Native,
    },
    { group: "Timbre and audio", name: "audio clips", coverage: Native, },
    { group: "Timbre and audio", name: "warp/time-stretch", coverage: Partial, },
    { group: "Timbre and audio", name: "effects chain", coverage: Partial, },
    { group: "Timbre and audio", name: "automation curves", coverage: Native, },
    { group: "Timbre and audio", name: "plugin state", coverage: OpaqueOnly, },
    { group: "Space and environment", name: "stereo pan", coverage: Native, },
    {
      group: "Space and environment",
      name: "object position",
      coverage: Native,
    },
    {
      group: "Space and environment",
      name: "spatial trajectory",
      coverage: Partial,
    },
    {
      group: "Space and environment",
      name: "reverb environment",
      coverage: Partial,
    },
    {
      group: "Space and environment",
      name: "channel configuration",
      coverage: Native,
    },
    { group: "Text and voice", name: "lyrics", coverage: Native, },
    { group: "Text and voice", name: "syllable alignment", coverage: Native, },
    { group: "Text and voice", name: "spoken text", coverage: Native, },
    { group: "Text and voice", name: "vocal articulation", coverage: Partial, },
    { group: "Structure", name: "sections and form", coverage: Native, },
    { group: "Structure", name: "repetition by reference", coverage: Native, },
    { group: "Structure", name: "variation", coverage: Native, },
    { group: "Structure", name: "harmony/chord labels", coverage: Native, },
    { group: "Structure", name: "motif relations", coverage: Native, },
    {
      group: "Notation and presentation",
      name: "staff notation",
      coverage: Native,
    },
    { group: "Notation and presentation", name: "beaming", coverage: Native, },
    {
      group: "Notation and presentation",
      name: "clefs and key signatures",
      coverage: Native,
    },
    {
      group: "Notation and presentation",
      name: "layout/engraving",
      coverage: Partial,
    },
    {
      group: "Notation and presentation",
      name: "graphic notation",
      coverage: Partial,
    },
    {
      group: "Notation and presentation",
      name: "braille notation",
      coverage: Partial,
    },
    {
      group: "Notation and presentation",
      name: "alternative notation systems",
      coverage: Native,
    },
    {
      group: "Body and gesture",
      name: "gesture trajectory",
      coverage: Partial,
    },
    { group: "Body and gesture", name: "breath", coverage: Partial, },
    { group: "Body and gesture", name: "dance movement", coverage: Partial, },
    { group: "Body and gesture", name: "conductor cues", coverage: Native, },
    {
      group: "Body and gesture",
      name: "coupled hands/instrument state",
      coverage: Native,
    },
    {
      group: "Process and interaction",
      name: "generative rules",
      coverage: Native,
    },
    {
      group: "Process and interaction",
      name: "adaptive states",
      coverage: Native,
    },
    {
      group: "Process and interaction",
      name: "live coding patterns",
      coverage: Native,
    },
    {
      group: "Process and interaction",
      name: "choice/underspecification",
      coverage: Native,
    },
    {
      group: "Process and interaction",
      name: "audience participation",
      coverage: Partial,
    },
    { group: "Process and interaction", name: "sync cues", coverage: Native, },
    { group: "Document and provenance", name: "authorship", coverage: Native, },
    {
      group: "Document and provenance",
      name: "version history",
      coverage: Partial,
    },
    {
      group: "Document and provenance",
      name: "takes and comping",
      coverage: Native,
    },
    {
      group: "Document and provenance",
      name: "editorial alternatives",
      coverage: Partial,
    },
    {
      group: "Document and provenance",
      name: "rights metadata",
      coverage: OpaqueOnly,
    },
    {
      group: "Document and provenance",
      name: "source provenance",
      coverage: OpaqueOnly,
    },
    {
      group: "Annotation and reception",
      name: "analysis labels",
      coverage: Native,
    },
    {
      group: "Annotation and reception",
      name: "performance commentary",
      coverage: Native,
    },
    {
      group: "Annotation and reception",
      name: "affect tags",
      coverage: Native,
    },
    {
      group: "Annotation and reception",
      name: "genre attribution",
      coverage: Native,
    },
    {
      group: "Annotation and reception",
      name: "confidence/evidence",
      coverage: Native,
    },
    {
      group: "Relations and identity",
      name: "stable note identity",
      coverage: Native,
    },
    {
      group: "Relations and identity",
      name: "alignment between planes",
      coverage: Native,
    },
    {
      group: "Relations and identity",
      name: "derivation links",
      coverage: Native,
    },
    {
      group: "Relations and identity",
      name: "correspondence links",
      coverage: Native,
    },
    {
      group: "Relations and identity",
      name: "transformation history",
      coverage: Native,
    },
    { group: "Extension", name: "unknown entity kinds", coverage: Native, },
    { group: "Extension", name: "opaque payloads", coverage: Native, },
    { group: "Extension", name: "custom attributes", coverage: Native, },
  ]
}

///|
pub fn coverage_counts() -> (Int32, Int32, Int32, Int32) {
  let mut native = 0
  let mut partial = 0
  let mut opaque_count = 0
  let mut missing = 0
  for f in catalog() {
    match f.coverage {
      Native => native = native + 1
      Partial => partial = partial + 1
      OpaqueOnly => opaque_count = opaque_count + 1
      Missing => missing = missing + 1
    }
  }
  (native, partial, opaque_count, missing)
}

///|
pub fn catalog_report() -> String {
  let (native, partial, opaque_count, missing) = coverage_counts()
  "catalog: 82 items, native=\{native} partial=\{partial} opaque=\{opaque_count} missing=\{missing}\n"
}
