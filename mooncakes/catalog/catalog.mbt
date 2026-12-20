///|
/// The 82-item expression catalog, measured instead of
/// self-assessed.
///
/// Every item has a probe (see probes.mbt): a project built
/// in the closest representation the current model offers,
/// a predicate stating what the item means in that project,
/// and checks for the operations that should handle it.
/// The harness runs each probe through construction, a
/// markup round trip, an edit operation, SMF, MusicXML and
/// DAWproject export (with loss reports), and an
/// interpretation check
/// (some subsystem computing with the item, not just storing
/// it). The verdict is derived mechanically from those
/// outcomes by `classify`; there is no hand-written label
/// anywhere in the catalog.
///
/// Verdicts:
/// - Typed: typed representation, and construction, round
///   trip, edit, export and interpretation all preserve the
///   meaning the predicate states.
/// - Partial: the item is stored and some machine handling
///   exists, but at least one of those steps loses or
///   ignores the meaning.
/// - PreservedOnly: the item round-trips through markup as
///   a generic entity or opaque payload, but no export or
///   interpretation check passes. Storage, not handling.
/// - Missing: the item cannot even be constructed and
///   preserved.
///
/// An absent export or interpretation check in a probe means
/// no code path in the converters or subsystems handles the
/// item; the probe definition is the record of that claim
/// and is meant to be reviewed like a test.

///|
#derive(Eq, Debug)
pub(all) enum Representation {
  TypedRepresentation
  GenericRepresentation
  OpaqueRepresentation
}

///|
pub fn Representation::name(self : Representation) -> String {
  match self {
    TypedRepresentation => "typed"
    GenericRepresentation => "generic"
    OpaqueRepresentation => "opaque"
  }
}

///|
#derive(Eq, Debug)
pub(all) enum Verdict {
  Typed
  Partial
  PreservedOnly
  Missing
}

///|
pub fn Verdict::name(self : Verdict) -> String {
  match self {
    Typed => "typed"
    Partial => "partial"
    PreservedOnly => "preserved-only"
    Missing => "missing"
  }
}

///|
#derive(Eq, Debug)
pub(all) struct Outcome {
  built : Bool
  roundtrip : Bool
  edited : Bool
  exported : Bool
  interpreted : Bool
}

///|
/// What an export check may inspect: the artifacts, the
/// loss reports, and the re-imports. Meaning preserved in
/// the artifact itself (a pitch-bend event, a pedal control
/// change) counts, even when our own importer drops it;
/// being named in a loss report does not count.
pub(all) struct Exported {
  smf : Bytes
  smf_report : @ir.LossReport
  xml : String
  xml_report : @ir.LossReport
  dawproject : Bytes
  dawproject_report : @ir.LossReport
  smf_back : @ir.Project
  xml_back : @ir.Project
  dawproject_back : @ir.Project
}

///|
pub(all) struct Probe {
  group : String
  name : String
  repr : Representation
  build : () -> @ir.Project
  check : (@ir.Project) -> Bool
  edit : (@ir.Project) -> @ir.Project
  edit_check : (@ir.Project) -> Bool
  export_check : (Exported) -> Bool
  interpret : (@ir.Project) -> Bool
}

///|
pub(all) struct Result {
  group : String
  name : String
  repr : Representation
  outcome : Outcome
  verdict : Verdict
}

///|
/// The whole judgment, in one place. Everything else is
/// measurement.
pub fn classify(repr : Representation, outcome : Outcome) -> Verdict {
  if !outcome.built {
    Missing
  } else if repr == TypedRepresentation &&
    outcome.roundtrip &&
    outcome.edited &&
    outcome.exported &&
    outcome.interpreted {
    Typed
  } else if repr != TypedRepresentation &&
    outcome.roundtrip &&
    !outcome.exported &&
    !outcome.interpreted {
    PreservedOnly
  } else if !outcome.roundtrip && !outcome.exported && !outcome.interpreted {
    Missing
  } else {
    Partial
  }
}

///|
pub fn evaluate(probe : Probe) -> Result {
  let project = (probe.build)()
  let built = (probe.check)(project)
  let roundtripped = @markup.parse(@markup.to_markup(project)).project
  let roundtrip = (probe.check)(roundtripped)
  let edited = (probe.edit_check)((probe.edit)(project))
  let (smf, smf_report) = @convert.export_smf(project)
  let (xml, xml_report) = @convert.export_musicxml(project)
  let (smf_back, _) = @convert.import_smf(smf)
  let (xml_back, _) = @convert.import_musicxml(xml)
  let (dawproject, dawproject_report) = @convert.export_dawproject(project)
  let (dawproject_back, _) = @convert.import_dawproject(dawproject)
  let exported = (probe.export_check)({
    smf,
    smf_report,
    xml,
    xml_report,
    dawproject,
    dawproject_report,
    smf_back,
    xml_back,
    dawproject_back,
  })
  let interpreted = (probe.interpret)(project)
  let outcome = { built, roundtrip, edited, exported, interpreted, }
  {
    group: probe.group,
    name: probe.name,
    repr: probe.repr,
    outcome,
    verdict: classify(probe.repr, outcome),
  }
}

///|
pub fn results() -> Array[Result] {
  let out : Array[Result] = []
  for probe in probes() {
    out.push(evaluate(probe))
  }
  out
}

///|
pub fn counts_of(all : Array[Result]) -> (Int32, Int32, Int32, Int32) {
  let mut typed = 0
  let mut partial = 0
  let mut preserved = 0
  let mut missing = 0
  for result in all {
    match result.verdict {
      Typed => typed = typed + 1
      Partial => partial = partial + 1
      PreservedOnly => preserved = preserved + 1
      Missing => missing = missing + 1
    }
  }
  (typed, partial, preserved, missing)
}

///|
pub fn counts() -> (Int32, Int32, Int32, Int32) {
  counts_of(results())
}

///|
pub fn report() -> String {
  let all = results()
  let (typed, partial, preserved, missing) = counts_of(all)
  let mut out = "catalog: \{all.length()} items, typed=\{typed} partial=\{partial} preserved-only=\{preserved} missing=\{missing}\n"
  for result in all {
    let o = result.outcome
    out = out +
      "\{result.group} / \{result.name}: \{result.verdict.name()} (repr=\{result.repr.name()} built=\{o.built} roundtrip=\{o.roundtrip} edit=\{o.edited} export=\{o.exported} interpret=\{o.interpreted})\n"
  }
  out
}
