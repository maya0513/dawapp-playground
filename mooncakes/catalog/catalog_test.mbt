///|
test "catalog verdicts are derived from probe outcomes" {
  let all = @catalog.results()
  @debug.assert_eq(all.length(), 82)
  let (typed, partial, preserved, missing) = @catalog.counts()
  @debug.assert_eq(typed + partial + preserved + missing, 82)
  // Every item at least constructs and round-trips: the
  // generic entity and opaque mechanisms preserve anything,
  // which is exactly why preserved-only is its own verdict.
  @debug.assert_eq(missing, 0)
  // The measured split, locked so that an improvement or a
  // regression has to update the documentation with it.
  @debug.assert_eq(typed, 15)
  @debug.assert_eq(partial, 31)
  @debug.assert_eq(preserved, 36)
  for result in all {
    @debug.assert_eq(result.outcome.built, true)
    @debug.assert_eq(result.outcome.roundtrip, true)
    @debug.assert_eq(
      result.verdict,
      @catalog.classify(result.repr, result.outcome),
    )
  }
  let report = @catalog.report()
  @debug.assert_eq(report.length() > 1000, true)
}

///|
test "typed and preserved-only are separated by handling" {
  let verdict_of = fn(name : String) {
    let mut found = @catalog.Verdict::Missing
    for result in @catalog.results() {
      if result.name == name {
        found = result.verdict
      }
    }
    found
  }
  // Typed fields that survive edit, export and use.
  @debug.assert_eq(verdict_of("beat position"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("velocity"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("lyrics"), @catalog.Verdict::Typed)
  // Stored, but a step loses or ignores the meaning.
  @debug.assert_eq(verdict_of("spelled pitch"), @catalog.Verdict::Partial)
  // MusicXML now carries meter, dynamics marks and note
  // ids, so these are typed; harmony, beaming, clefs and
  // repetition moved from preserved-only to partial.
  @debug.assert_eq(verdict_of("meter map"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("dynamics marks"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("stable note identity"), @catalog.Verdict::Typed)
  @debug.assert_eq(
    verdict_of("harmony/chord labels"),
    @catalog.Verdict::Partial,
  )
  @debug.assert_eq(verdict_of("beaming"), @catalog.Verdict::Partial)
  @debug.assert_eq(
    verdict_of("clefs and key signatures"),
    @catalog.Verdict::Partial,
  )
  @debug.assert_eq(
    verdict_of("repetition by reference"),
    @catalog.Verdict::Partial,
  )
  @debug.assert_eq(verdict_of("pedal"), @catalog.Verdict::Partial)
  // DAWproject export moved these: volume automation and
  // microtiming now survive every step; plug-in state is
  // embedded and restored, but still not interpreted.
  @debug.assert_eq(verdict_of("automation curves"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("hairpins"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("microtiming"), @catalog.Verdict::Typed)
  @debug.assert_eq(verdict_of("plugin state"), @catalog.Verdict::Partial)
  // CLAP hosting moved synthesis parameters from storage
  // to handling: identified parameters with values cross
  // DAWproject and become timed host events.
  @debug.assert_eq(
    verdict_of("synthesis parameters"),
    @catalog.Verdict::Partial,
  )
  @debug.assert_eq(verdict_of("sections and form"), @catalog.Verdict::Partial)
  @debug.assert_eq(verdict_of("audio clips"), @catalog.Verdict::Partial)
  // Preserved without interpretation.
  @debug.assert_eq(
    verdict_of("graphic notation"),
    @catalog.Verdict::PreservedOnly,
  )
  @debug.assert_eq(verdict_of("affect tags"), @catalog.Verdict::PreservedOnly)
}

///|
test "classify covers every verdict" {
  let full : @catalog.Outcome = {
    built: true,
    roundtrip: true,
    edited: true,
    exported: true,
    interpreted: true,
  }
  @debug.assert_eq(
    @catalog.classify(@catalog.Representation::TypedRepresentation, full),
    @catalog.Verdict::Typed,
  )
  @debug.assert_eq(
    @catalog.classify(@catalog.Representation::TypedRepresentation, {
      ..full,
      exported: false,
    }),
    @catalog.Verdict::Partial,
  )
  @debug.assert_eq(
    @catalog.classify(@catalog.Representation::GenericRepresentation, {
      built: true,
      roundtrip: true,
      edited: false,
      exported: false,
      interpreted: false,
    }),
    @catalog.Verdict::PreservedOnly,
  )
  @debug.assert_eq(
    @catalog.classify(@catalog.Representation::OpaqueRepresentation, {
      built: false,
      roundtrip: false,
      edited: false,
      exported: false,
      interpreted: false,
    }),
    @catalog.Verdict::Missing,
  )
  @debug.assert_eq(
    @catalog.classify(@catalog.Representation::TypedRepresentation, {
      built: true,
      roundtrip: false,
      edited: false,
      exported: false,
      interpreted: false,
    }),
    @catalog.Verdict::Missing,
  )
  @debug.assert_eq(@catalog.Verdict::Typed.name(), "typed")
  @debug.assert_eq(@catalog.Verdict::Partial.name(), "partial")
  @debug.assert_eq(@catalog.Verdict::PreservedOnly.name(), "preserved-only")
  @debug.assert_eq(@catalog.Verdict::Missing.name(), "missing")
  @debug.assert_eq(@catalog.Representation::TypedRepresentation.name(), "typed")
  @debug.assert_eq(
    @catalog.Representation::GenericRepresentation.name(),
    "generic",
  )
  @debug.assert_eq(
    @catalog.Representation::OpaqueRepresentation.name(),
    "opaque",
  )
}

///|
test "counts_of counts every verdict" {
  let outcome : @catalog.Outcome = {
    built: true,
    roundtrip: true,
    edited: true,
    exported: true,
    interpreted: true,
  }
  let synthetic : Array[@catalog.Result] = [
    {
      group: "G",
      name: "t",
      repr: @catalog.Representation::TypedRepresentation,
      outcome,
      verdict: @catalog.Verdict::Typed,
    },
    {
      group: "G",
      name: "p",
      repr: @catalog.Representation::TypedRepresentation,
      outcome,
      verdict: @catalog.Verdict::Partial,
    },
    {
      group: "G",
      name: "k",
      repr: @catalog.Representation::GenericRepresentation,
      outcome,
      verdict: @catalog.Verdict::PreservedOnly,
    },
    {
      group: "G",
      name: "m",
      repr: @catalog.Representation::OpaqueRepresentation,
      outcome,
      verdict: @catalog.Verdict::Missing,
    },
  ]
  let (typed, partial, preserved, missing) = @catalog.counts_of(synthetic)
  @debug.assert_eq(typed, 1)
  @debug.assert_eq(partial, 1)
  @debug.assert_eq(preserved, 1)
  @debug.assert_eq(missing, 1)
}
