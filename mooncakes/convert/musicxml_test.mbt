///|
fn contains_xml(text : String, needle : String) -> Bool {
  let mut found = false
  if needle.length() <= text.length() {
    for i in 0..<=(text.length() - needle.length()) {
      if text[i:i + needle.length()] == needle {
        found = true
      }
    }
  }
  found
}

///|
fn entity_of_kind(
  project : @ir.Project,
  kind : String,
  label : String,
) -> @ir.Entity? {
  for entity in project.entities {
    if entity.kind == kind && entity.label == label {
      return Some(entity)
    }
  }
  None
}

///|
fn has_kind(project : @ir.Project, kind : String) -> Bool {
  for entity in project.entities {
    if entity.kind == kind {
      return true
    }
  }
  false
}

///|
const RICH_XML : String = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" +
  "<!DOCTYPE score-partwise PUBLIC \"-//Recordare//DTD MusicXML 4.0 Partwise//EN\" \"http://www.musicxml.org/dtds/partwise.dtd\">\n" +
  "<score-partwise version=\"4.0\">\n" +
  "<work><work-title>Rich &amp; Test</work-title></work>\n" +
  "<identification><creator type=\"composer\">Test Composer</creator>" +
  "<rights>CC0</rights><encoding><software>Other</software></encoding></identification>\n" +
  "<defaults><scaling><millimeters>7</millimeters></scaling></defaults>\n" +
  "<credit><credit-words>Words</credit-words></credit>\n" +
  "<part-list>\n" +
  "<part-group type=\"start\" number=\"1\"><group-name>Ensemble</group-name>" +
  "<group-symbol>brace</group-symbol><group-barline>yes</group-barline></part-group>\n" +
  "<score-part id=\"P1\"><part-name>Clarinet</part-name>" +
  "<part-abbreviation>Cl.</part-abbreviation>" +
  "<score-instrument id=\"P1-I1\"><instrument-name>Clarinet in Bb</instrument-name></score-instrument>" +
  "<midi-instrument id=\"P1-I1\"><midi-channel>1</midi-channel>" +
  "<midi-program>72</midi-program><volume>80</volume><pan>-30</pan></midi-instrument></score-part>\n" +
  "<score-part id=\"P2\"><part-name>Piano</part-name>" +
  "<score-instrument id=\"P2-I1\"><instrument-name>Piano</instrument-name></score-instrument></score-part>\n" +
  "<part-group type=\"stop\" number=\"1\"/>\n</part-list>\n" +
  "<part id=\"P1\">\n" +
  "<measure number=\"0\" implicit=\"yes\">\n" +
  "<attributes><divisions>12</divisions>" +
  "<key><fifths>-2</fifths><mode>minor</mode></key>" +
  "<time><beats>3</beats><beat-type>4</beat-type></time>" +
  "<clef><sign>G</sign><line>2</line></clef>" +
  "<transpose><diatonic>-1</diatonic><chromatic>-2</chromatic></transpose></attributes>\n" +
  "<direction placement=\"below\"><direction-type><dynamics><mf/></dynamics></direction-type>" +
  "<sound dynamics=\"71\"/></direction>\n" +
  "<harmony><root><root-step>G</root-step></root>" +
  "<kind text=\"m7\">minor-seventh</kind>" +
  "<bass><bass-step>D</bass-step></bass>" +
  "<degree><degree-value>9</degree-value><degree-alter>0</degree-alter>" +
  "<degree-type>add</degree-type></degree></harmony>\n" +
  "<note><grace slash=\"yes\"/><pitch><step>D</step><octave>5</octave></pitch>" +
  "<voice>1</voice><type>eighth</type></note>\n" +
  "<note id=\"main1\"><pitch><step>C</step><octave>5</octave></pitch>" +
  "<duration>12</duration><voice>1</voice><type>quarter</type>" +
  "<accidental>natural</accidental>" +
  "<lyric number=\"1\"><syllabic>begin</syllabic><text>sa</text></lyric>" +
  "<lyric number=\"2\"><text>do</text></lyric></note>\n" +
  "<note><chord/><pitch><step>E</step><alter>-1</alter><octave>5</octave></pitch>" +
  "<duration>12</duration><voice>1</voice><type>quarter</type></note>\n" +
  "</measure>\n" +
  "<measure number=\"1\">\n" +
  "<print new-system=\"yes\"/>\n" +
  "<attributes><key><cancel>-2</cancel><fifths>1</fifths></key>" +
  "<time symbol=\"compound\"><beats>6</beats><beat-type>8</beat-type></time></attributes>\n" +
  "<direction placement=\"above\"><direction-type><rehearsal>A</rehearsal></direction-type></direction>\n" +
  "<direction><direction-type><words>a tempo</words></direction-type></direction>\n" +
  "<direction><direction-type><metronome><beat-unit>quarter</beat-unit>" +
  "<beat-unit-dot/><per-minute>60</per-minute></metronome></direction-type>" +
  "<sound tempo=\"90\"/></direction>\n" +
  "<direction><direction-type><wedge type=\"crescendo\" number=\"1\"/></direction-type></direction>\n" +
  "<direction><direction-type><pedal type=\"start\" line=\"yes\"/></direction-type></direction>\n" +
  "<note><pitch><step>D</step><octave>5</octave></pitch><duration>4</duration>" +
  "<tie type=\"start\"/><voice>1</voice><type>eighth</type>" +
  "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>" +
  "<stem>up</stem><beam number=\"1\">begin</beam>" +
  "<notations><tied type=\"start\"/><slur type=\"start\" number=\"1\"/>" +
  "<tuplet type=\"start\" number=\"1\" bracket=\"yes\"/>" +
  "<articulations><staccato/><accent/></articulations>" +
  "<ornaments><trill-mark/></ornaments></notations>" +
  "<lyric><syllabic>middle</syllabic><text>ku</text></lyric></note>\n" +
  "<note><pitch><step>D</step><octave>5</octave></pitch><duration>4</duration>" +
  "<tie type=\"stop\"/><voice>1</voice><type>eighth</type>" +
  "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>" +
  "<beam number=\"1\">continue</beam>" +
  "<notations><tied type=\"stop\"/></notations></note>\n" +
  "<note><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration>" +
  "<voice>1</voice><type>eighth</type>" +
  "<time-modification><actual-notes>3</actual-notes><normal-notes>2</normal-notes></time-modification>" +
  "<beam number=\"1\">end</beam>" +
  "<notations><slur type=\"stop\" number=\"1\"/><tuplet type=\"stop\" number=\"1\"/>" +
  "<technical><fingering>3</fingering></technical>" +
  "<fermata type=\"upright\"/><arpeggiate/></notations></note>\n" +
  "<note><rest/><duration>6</duration><voice>1</voice><type>eighth</type></note>\n" +
  "<note><rest/><duration>18</duration><voice>1</voice><type>quarter</type><dot/></note>\n" +
  "<backup><duration>36</duration></backup>\n" +
  "<note><pitch><step>G</step><octave>4</octave></pitch><duration>36</duration>" +
  "<voice>2</voice><type>half</type><dot/>" +
  "<notations><glissando type=\"start\" number=\"1\">gliss.</glissando></notations></note>\n" +
  "<barline location=\"right\"><bar-style>light-heavy</bar-style>" +
  "<ending number=\"1\" type=\"start\">1.</ending>" +
  "<repeat direction=\"backward\" times=\"2\"/></barline>\n" +
  "</measure>\n</part>\n" +
  "<part id=\"P2\">\n" +
  "<measure number=\"0\" implicit=\"yes\">\n" +
  "<attributes><divisions>12</divisions><staves>2</staves>" +
  "<key><fifths>-2</fifths></key>" +
  "<time><beats>3</beats><beat-type>4</beat-type></time>" +
  "<clef number=\"1\"><sign>G</sign><line>2</line></clef>" +
  "<clef number=\"2\"><sign>F</sign><line>4</line></clef></attributes>\n" +
  "<direction><direction-type><dynamics><f/></dynamics></direction-type></direction>\n" +
  "<figured-bass><figure><prefix>#</prefix><figure-number>6</figure-number></figure></figured-bass>\n" +
  "<note><pitch><step>B</step><alter>-1</alter><octave>4</octave></pitch>" +
  "<duration>12</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>\n" +
  "<backup><duration>12</duration></backup>\n" +
  "<note><pitch><step>B</step><alter>-1</alter><octave>2</octave></pitch>" +
  "<duration>12</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>\n" +
  "</measure>\n" +
  "<measure number=\"1\">\n" +
  "<direction><direction-type><wedge type=\"stop\" number=\"1\"/></direction-type></direction>\n" +
  "<direction><direction-type><pedal type=\"stop\"/></direction-type></direction>\n" +
  "<direction><direction-type><segno/></direction-type></direction>\n" +
  "<note><pitch><step>C</step><octave>5</octave></pitch><duration>36</duration>" +
  "<voice>1</voice><type>half</type><dot/><staff>1</staff></note>\n" +
  "<barline><bar-style>light-heavy</bar-style></barline>\n" +
  "</measure>\n</part>\n</score-partwise>\n"

///|
test "musicxml rich import" {
  let (project, report) = @convert.import_musicxml(RICH_XML)
  @debug.assert_eq(project.title, "Rich & Test")
  @debug.assert_eq(project.registries.length(), 1)
  @debug.assert_eq(project.registries[0].name, "Test Composer")
  @debug.assert_eq(project.opaque_items.length(), 1)
  // Clarinet: grace, main, chord, triplet x3, voice 2.
  // Piano: two staves, then a dotted half.
  @debug.assert_eq(project.notes.length(), 10)
  let main = project.notes[1]
  @debug.assert_eq(main.id, "main1")
  @debug.assert_eq(main.track, "Clarinet")
  @debug.assert_eq(main.spelled, "C5")
  // Written C5 sounds Bb4 through the transpose.
  @debug.assert_eq(main.midi, 70)
  @debug.assert_eq(main.lyric, "sa")
  @debug.assert_eq(main.velocity, 90)
  @debug.assert_eq(project.notes[0].articulation, "grace")
  @debug.assert_eq(project.notes[2].start, main.start)
  @debug.assert_eq(project.notes[3].duration, @ir.Rational::new(1, 3))
  @debug.assert_eq(project.notes[3].articulation, "staccato")
  @debug.assert_eq(project.bpm, 90.0)
  @debug.assert_eq(project.meter_map.length(), 2)
  @debug.assert_eq(project.meter_map[1].beats, 6)
  @debug.assert_eq(project.meter_map[1].unit, 8)
  for
    kind in [
      "track", "part-group", "measure", "key-signature", "time-signature", "clef",
      "transpose", "dynamics", "wedge", "words", "tempo-mark", "pedal", "section",
      "segno", "chord", "figured-bass", "barline", "print", "rest", "note-notation",
    ] {
    @debug.assert_eq(has_kind(project, kind), true)
  }
  match entity_of_kind(project, "chord", "Gm7/D") {
    Some(chord) => @debug.assert_eq(chord.attr("degrees"), "9:0:add")
    None => @debug.assert_eq(true, false)
  }
  match entity_of_kind(project, "dynamics", "mf") {
    Some(dynamics) => @debug.assert_eq(dynamics.attr("track"), "Clarinet")
    None => @debug.assert_eq(true, false)
  }
  // Layout and encoding are named, not silently dropped.
  let mut dropped_text = ""
  for item in report.dropped {
    dropped_text = dropped_text + item + ";"
  }
  @debug.assert_eq(contains_xml(dropped_text, "layout/engraving"), true)
  @debug.assert_eq(contains_xml(dropped_text, "identification: encoding"), true)
}

///|
test "musicxml rich round trip" {
  let (project, _) = @convert.import_musicxml(RICH_XML)
  let (xml, export_report) = @convert.export_musicxml(project)
  for
    needle in [
      "<transpose>", "<chromatic>-2</chromatic>", "<grace slash=\"yes\"/>", "<chord/>",
      "<actual-notes>3</actual-notes>", "<tuplet type=\"start\"", "<dynamics><mf/></dynamics>",
      "<wedge type=\"crescendo\"", "<harmony>", "<kind text=\"m7\">minor-seventh</kind>",
      "<repeat direction=\"backward\" times=\"2\"/>", "<ending number=\"1\" type=\"start\">1.</ending>",
      "<rehearsal>A</rehearsal>", "<figured-bass>", "<staves>2</staves>", "<clef number=\"2\">",
      "id=\"main1\"", "<lyric number=\"2\">", "<fingering>3</fingering>", "<fermata type=\"upright\"/>",
      "<part-group type=\"start\"", "<creator type=\"composer\">",
    ] {
    @debug.assert_eq(
      if contains_xml(xml, needle) {
        needle
      } else {
        ""
      },
      needle,
    )
  }
  @debug.assert_eq(export_report.format, "MusicXML")
  let (back, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(back.notes.length(), project.notes.length())
  // Same sounding notes in the same order.
  for i in 0..<project.notes.length() {
    @debug.assert_eq(back.notes[i].track, project.notes[i].track)
    @debug.assert_eq(back.notes[i].spelled, project.notes[i].spelled)
    @debug.assert_eq(back.notes[i].midi, project.notes[i].midi)
    @debug.assert_eq(back.notes[i].start, project.notes[i].start)
    @debug.assert_eq(back.notes[i].duration, project.notes[i].duration)
  }
  @debug.assert_eq(back.title, project.title)
  @debug.assert_eq(back.bpm, project.bpm)
}

///|
test "musicxml odd import branches" {
  // Timewise, entities, CDATA, comments, single quotes,
  // unknown elements named in the report.
  let (timewise, _) = @convert.import_musicxml(
    "<score-timewise><part-list><score-part id='P1'>" +
    "<part-name>Main</part-name></score-part></part-list>" +
    "<measure number='1'><part id='P1'>" +
    "<attributes><divisions>1</divisions></attributes>" +
    "<note><pitch><step>C</step><octave>4</octave></pitch>" +
    "<duration>1</duration></note></part></measure></score-timewise>",
  )
  @debug.assert_eq(timewise.notes.length(), 1)
  let (odd, odd_report) = @convert.import_musicxml(
    "<?xml version=\"1.0\"?><!-- comment -->" +
    "<score-partwise><movement-title>Odd &#8212; Title</movement-title>" +
    "<part-list><score-part id=\"P1\"><part-name>Main</part-name></score-part>" +
    "<score-part id=\"P2\"><part-name>Main</part-name></score-part></part-list>" +
    "<part id=\"P1\"><measure number=\"1\">" +
    "<attributes><divisions>4</divisions>" +
    "<key><key-step>C</key-step><key-alter>1</key-alter></key>" +
    "<time><beats>3</beats><beat-type>4</beat-type>" +
    "<beats>2</beats><beat-type>8</beat-type></time>" +
    "<staff-details number=\"1\"><staff-type>regular</staff-type>" +
    "<staff-lines>5</staff-lines>" +
    "<staff-tuning line=\"1\"><tuning-step>E</tuning-step>" +
    "<tuning-octave>2</tuning-octave></staff-tuning><capo>2</capo></staff-details>" +
    "<part-symbol top-staff=\"1\" bottom-staff=\"2\">brace</part-symbol>" +
    "<instruments>2</instruments>" +
    "<directive>play softly</directive>" +
    "<measure-style><multiple-rest>4</multiple-rest></measure-style>" +
    "<transpose><chromatic>12</chromatic><octave-change>1</octave-change>" +
    "<double/></transpose></attributes>" +
    "<direction><direction-type><dynamics><other-dynamics>subito</other-dynamics>" +
    "</dynamics></direction-type><sound tempo=\"fast\" dynamics=\"loud\" pan=\"left\"/></direction>" +
    "<direction><direction-type><octave-shift type=\"up\" size=\"8\"/></direction-type></direction>" +
    "<direction><direction-type><harp-pedals><pedal-tuning>" +
    "<pedal-step>D</pedal-step><pedal-alter>-1</pedal-alter></pedal-tuning>" +
    "</harp-pedals></direction-type></direction>" +
    "<direction><direction-type><scordatura><accord>" +
    "<tuning-step>G</tuning-step><tuning-octave>3</tuning-octave></accord>" +
    "</scordatura></direction-type></direction>" +
    "<direction><direction-type><damp/></direction-type></direction>" +
    "<direction><direction-type><principal-voice type=\"start\" symbol=\"Hauptstimme\"/>" +
    "</direction-type></direction>" +
    "<direction><direction-type><accordion-registration>" +
    "<accordion-high/><accordion-middle>2</accordion-middle><accordion-low/>" +
    "</accordion-registration></direction-type></direction>" +
    "<direction><direction-type><other-direction>custom</other-direction>" +
    "</direction-type></direction>" +
    "<direction><direction-type><words><![CDATA[a < b]]></words></direction-type></direction>" +
    "<harmony><function>ii</function><kind>minor</kind><frame/></harmony>" +
    "<note id=\"dup\"><unpitched><display-step>B</display-step>" +
    "<display-octave>4</display-octave></unpitched><duration>4</duration>" +
    "<voice>1</voice><type>quarter</type><notehead>x</notehead>" +
    "<play><ipa>ka</ipa><mute>on</mute></play><listen/></note>" +
    "<note id=\"dup\"><cue/><pitch><step>D</step><octave>4</octave></pitch>" +
    "<duration>2</duration><voice>1</voice><type>eighth</type>" +
    "<lyric><text>ha</text><extend type=\"start\"/><laughing/></lyric></note>" +
    "<note><rest measure=\"yes\"/><duration>8</duration></note>" +
    "<grouping type=\"start\"/><link/><bookmark/>" +
    "<barline location=\"middle\"><bar-style>dotted</bar-style></barline>" +
    "<unknown-thing/>" +
    "</measure></part>" +
    "<part id=\"P2\"><measure number=\"1\">" +
    "<note><pitch><step>E</step><alter>0.5</alter><octave>4</octave></pitch>" +
    "<duration>4</duration></note>" +
    "</measure></part></score-partwise>",
  )
  @debug.assert_eq(odd.title, "Odd — Title")
  @debug.assert_eq(odd.notes.length(), 3)
  @debug.assert_eq(odd.notes[2].spelled, "E4")
  @debug.assert_eq(odd.notes[2].cents, 50.0)
  let mut dropped_text = ""
  for item in odd_report.dropped {
    dropped_text = dropped_text + item + ";"
  }
  for
    needle in [
      "non-traditional key", "harmony frame", "unknown-thing", "sound tempo not a number",
      "lyric laughing",
    ] {
    @debug.assert_eq(contains_xml(dropped_text, needle), true)
  }
  for
    kind in [
      "staff-details", "staff-tuning", "part-symbol", "measure-style", "octave-shift",
      "harp-pedals", "scordatura", "direction-mark", "principal-voice", "accordion-registration",
      "other-direction", "words", "chord", "rest", "barline",
    ] {
    @debug.assert_eq(has_kind(odd, kind), true)
  }
  // Exporting the odd project writes those entities back.
  let (xml, _) = @convert.export_musicxml(odd)
  for
    needle in [
      "<octave-shift", "<harp-pedals>", "<scordatura>", "<damp/>", "<principal-voice",
      "<accordion-registration>", "<other-direction>", "<staff-details", "<staff-tuning",
      "<part-symbol", "<multiple-rest>", "<unpitched>", "<cue/>", "<other-dynamics>subito</other-dynamics>",
      "<function>ii</function>",
    ] {
    @debug.assert_eq(
      if contains_xml(xml, needle) {
        needle
      } else {
        ""
      },
      needle,
    )
  }
  let (bad, bad_report) = @convert.import_musicxml("<html/>")
  @debug.assert_eq(bad.notes.length(), 0)
  @debug.assert_eq(bad_report.dropped.length(), 1)
  let (empty, _) = @convert.import_musicxml("")
  @debug.assert_eq(empty.notes.length(), 0)
  // Playback jumps and multi-mark dynamics round trip.
  let (jump, _) = @convert.import_musicxml(
    "<score-partwise><part-list><score-part id=\"P1\">" +
    "<part-name>Main</part-name></score-part></part-list>" +
    "<part id=\"P1\"><measure number=\"1\">" +
    "<direction><direction-type><words>Fine</words></direction-type>" +
    "<sound fine=\"yes\"/></direction>" +
    "<direction><direction-type><dynamics><p/>" +
    "<other-dynamics>[</other-dynamics></dynamics></direction-type></direction>" +
    "<note><pitch><step>C</step><octave>4</octave></pitch>" +
    "<duration>1</duration></note>" +
    "<direction><direction-type><words>D.C.</words></direction-type>" +
    "<sound dacapo=\"yes\"/></direction>" +
    "<sound dalsegno=\"segno1\"/>" +
    "</measure></part></score-partwise>",
  )
  let (jump_xml, _) = @convert.export_musicxml(jump)
  @debug.assert_eq(contains_xml(jump_xml, "fine=\"yes\""), true)
  @debug.assert_eq(contains_xml(jump_xml, "dacapo=\"yes\""), true)
  @debug.assert_eq(
    contains_xml(
      jump_xml, "<dynamics><p/><other-dynamics>[</other-dynamics></dynamics>",
    ),
    true,
  )
}

///|
test "musicxml export of model entities" {
  let mut project = @ir.Project::empty("Entities")
  project = {
    ..project,
    bpm: 100.0,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(6),
        spelled="C4",
        midi=60,
        velocity=80,
        lyric="la",
      ),
      @ir.Note::new(
        id="n2",
        track="Main",
        start=@ir.Rational::from_int(6),
        duration=@ir.Rational::new(1, 7),
        spelled="D4",
        midi=62,
      ),
    ],
    entities: [
      {
        id: "e1",
        plane: @ir.Plane::Structure,
        kind: "section",
        label: "chorus",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("form", "AABA")],
      },
      {
        id: "e2",
        plane: @ir.Plane::Structure,
        kind: "chord",
        label: "Bb7/D",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("chord", "Bb7/D")],
      },
      {
        id: "e3",
        plane: @ir.Plane::Annotation,
        kind: "dynamics",
        label: "mf",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("level", "mf")],
      },
      {
        id: "e4",
        plane: @ir.Plane::Presentation,
        kind: "beam",
        label: "group-1",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("notes", "n1,n2")],
      },
      {
        id: "e5",
        plane: @ir.Plane::Presentation,
        kind: "clef-key",
        label: "bass",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("clef", "F"), ("fifths", "-1")],
      },
      {
        id: "e6",
        plane: @ir.Plane::Body,
        kind: "gesture",
        label: "arc",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(1),
        attrs: [],
      },
    ],
    choices: [{ id: "c1", options: ["a", "b"], chosen: "", }],
    links: [{ from_id: "n1", to_id: "n2", kind: "aligns", }],
    opaque_items: [{ id: "o1", format: "x", payload: "y", }],
    registries: [
      {
        id: "koto",
        kind: @ir.RegistryKind::Instrument,
        name: "Koto",
        state: "",
      },
    ],
    tempo_map: [{ at: @ir.Rational::from_int(4), bpm: 60.0, }],
    meter_map: [
      { at: @ir.Rational::from_int(0), beats: 4, unit: 4, },
      { at: @ir.Rational::from_int(4), beats: 3, unit: 4, },
    ],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "pitch-bend",
        value: 2.0,
        interp: "linear",
      },
    ],
  }
  let (xml, report) = @convert.export_musicxml(project)
  // The long note crosses the 4/4 barline and is tied.
  @debug.assert_eq(contains_xml(xml, "<tie type=\"start\"/>"), true)
  @debug.assert_eq(contains_xml(xml, "<tie type=\"stop\"/>"), true)
  @debug.assert_eq(contains_xml(xml, "<rehearsal>chorus</rehearsal>"), true)
  @debug.assert_eq(contains_xml(xml, "<root-step>B</root-step>"), true)
  @debug.assert_eq(contains_xml(xml, "<fifths>-1</fifths>"), true)
  @debug.assert_eq(contains_xml(xml, "<sign>F</sign>"), true)
  @debug.assert_eq(contains_xml(xml, "<beats>3</beats>"), true)
  let mut dropped_text = ""
  for item in report.dropped {
    dropped_text = dropped_text + item + ";"
  }
  for
    needle in [
      "entity kind: gesture", "choices", "links", "automation: pitch-bend",
    ] {
    @debug.assert_eq(contains_xml(dropped_text, needle), true)
  }
  let (back, _) = @convert.import_musicxml(xml)
  // Split note returns as two tied notes plus the septuplet-ish note.
  @debug.assert_eq(back.notes.length(), 3)
  @debug.assert_eq(back.notes[2].duration, @ir.Rational::new(1, 7))
}

///|
test "musicxml automation becomes dynamics" {
  let mut project = @ir.Project::empty("Hairpin")
  project = {
    ..project,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="C4",
        midi=60,
      ),
    ],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.2,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(4),
        param: "volume",
        value: 0.9,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(0),
        param: "pan",
        value: -0.5,
        interp: "step",
      },
    ],
  }
  let (xml, _) = @convert.export_musicxml(project)
  @debug.assert_eq(contains_xml(xml, "<wedge type=\"crescendo\"/>"), true)
  @debug.assert_eq(contains_xml(xml, "<wedge type=\"stop\"/>"), true)
  @debug.assert_eq(contains_xml(xml, "<sound pan=\"-45\"/>"), true)
  let (back, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(has_kind(back, "wedge"), true)
  @debug.assert_eq(has_kind(back, "dynamics"), true)
}

///|
test "musicxml parser oddities" {
  // DOCTYPE internal subset, entities, hex references,
  // malformed references kept as written, stray markup.
  let (project, _) = @convert.import_musicxml(
    "<!DOCTYPE score-partwise [ <!ENTITY x \"y\"> ]>" +
    "<score-partwise><movement-title>  A &quot;B&quot; &#x43; &#xZZ; " +
    "&#99999999; &#x; &#; &unknown; &amp </movement-title>" +
    "<part-list><score-part id=\"P1\"></score-part></part-list>" +
    "<part id=\"P1\"><measure number=\"1\">" +
    "<note><pitch><step>C</step><octave>4</octave></pitch>" +
    "<duration>1</duration></note>" +
    "</measure></part></score-partwise>",
  )
  @debug.assert_eq(project.notes.length(), 1)
  @debug.assert_eq(contains_xml(project.title, "A \"B\" C"), true)
  // Unterminated comment / processing instruction / CDATA.
  for
    text in [
      "<!-- never closed",
      "<score-partwise><part id=\"P1",
      "<?xml never closed",
      "<score-partwise><movement-title><![CDATA[open",
      "<score-partwise><part-list><score-part id=\"P1\"/></part-list>" +
      "<part id=\"P1\"><measure><note @><pitch><step>C</step>" +
      "<octave>4</octave></pitch><duration>1</duration></note>" +
      "<!-- tail --><?pi data?></measure></part></score-partwise>",
      "<score-partwise><part-list><score-part id=\"P1\"/></part-list>" +
      "<part id=\"P1\"><measure><note><pitch><step>C</step>" +
      "<octave>4</octave></pitch><duration>1</duration><</note>" +
      "</measure></part></score-partwise>",
    ] {
    let (_, _) = @convert.import_musicxml(text)
  }
}

///|
test "musicxml kitchen sink import" {
  let xml = "<score-partwise>" +
    "<identification><creator>Anonymous</creator>" +
    "<creator type=\"composer\">Composer</creator></identification>" +
    "<part-list>" +
    "<score-part id=\"P1\"><part-name>Main</part-name>" +
    "<part-abbreviation>M.</part-abbreviation>" +
    "<score-instrument id=\"P1-I1\"><instrument-name>Piano</instrument-name>" +
    "<instrument-sound>keyboard.piano</instrument-sound></score-instrument>" +
    "<midi-instrument id=\"P1-I1\"><midi-channel>1</midi-channel>" +
    "<midi-program>1</midi-program><volume>80</volume><pan>-10</pan>" +
    "</midi-instrument></score-part>" +
    "<score-part id=\"P2\"><part-name>Second</part-name></score-part>" +
    "</part-list>" +
    "<part id=\"P1\">" +
    "<measure number=\"1\">" +
    "<print new-page=\"yes\"><system-layout/></print>" +
    "<attributes><divisions>abc</divisions><divisions>2</divisions>" +
    "<time><senza-misura/></time>" +
    "<staves>2</staves>" +
    "<clef number=\"1\"><sign>C</sign></clef>" +
    "<clef number=\"2\"><sign>F</sign></clef>" +
    "<staff-details number=\"1\"><staff-type>regular</staff-type>" +
    "<staff-lines>5</staff-lines><staff-tuning line=\"1\">" +
    "<tuning-step>E</tuning-step><tuning-alter>-1</tuning-alter>" +
    "<tuning-octave>2</tuning-octave></staff-tuning><capo>1</capo>" +
    "</staff-details>" +
    "<transpose number=\"1\"><diatonic>-1</diatonic><chromatic>-2</chromatic>" +
    "<octave-change>-1</octave-change></transpose>" +
    "<measure-style><slash type=\"start\" slashes=\"2\" use-dots=\"yes\" " +
    "use-stems=\"yes\"/></measure-style>" +
    "<unknown-attributes/>" +
    "</attributes>" +
    "<direction><direction-type><dynamics><pp/></dynamics></direction-type>" +
    "<sound dynamics=\"200\"/></direction>" +
    "<direction><direction-type><dynamics><pp/></dynamics></direction-type></direction>" +
    "<direction><direction-type><dynamics><mp/></dynamics></direction-type></direction>" +
    "<direction><direction-type><dynamics><ff/></dynamics></direction-type></direction>" +
    "<direction><direction-type><dynamics><ffff/></dynamics></direction-type></direction>" +
    "<direction><direction-type><metronome parentheses=\"yes\">" +
    "<beat-unit>half</beat-unit><beat-unit-dot/><beat-unit-dot/>" +
    "<per-minute>60</per-minute><metronome-note/></metronome>" +
    "</direction-type><voice>1</voice><staff>1</staff></direction>" +
    "<direction><direction-type><metronome><beat-unit>quarter</beat-unit>" +
    "<per-minute>fast</per-minute></metronome></direction-type></direction>" +
    "<direction><direction-type><pedal type=\"change\" line=\"yes\" sign=\"yes\"/>" +
    "</direction-type></direction>" +
    "<direction><direction-type><dashes type=\"start\" number=\"1\"/>" +
    "</direction-type></direction>" +
    "<direction><direction-type><image source=\"x.png\"/></direction-type>" +
    "<listening/></direction>" +
    "<direction><sound fine=\"yes\"/></direction>" +
    "<harmony><root><root-step>C</root-step></root><kind>major</kind></harmony>" +
    "<harmony><root><root-step>D</root-step><root-alter>1</root-alter></root>" +
    "<kind use-symbols=\"yes\">augmented</kind><inversion>1</inversion>" +
    "<bass><bass-step>F</bass-step><bass-alter>1</bass-alter></bass>" +
    "<degree><degree-value>9</degree-value><degree-alter>1</degree-alter>" +
    "<degree-type>add</degree-type></degree><staff>1</staff></harmony>" +
    "<harmony><numeral><numeral-root>2</numeral-root>" +
    "<numeral-alter>-1</numeral-alter></numeral><kind>minor</kind></harmony>" +
    "<harmony><kind>minor</kind></harmony>" +
    "<note print-object=\"no\" attack=\"10\" release=\"20\" dynamics=\"loud\">" +
    "<pitch><step>D</step><alter>wide</alter><octave>4</octave></pitch>" +
    "<type size=\"cue\">quarter</type><dot/><dot/>" +
    "<accidental cautionary=\"yes\" editorial=\"yes\">natural</accidental>" +
    "<time-modification><actual-notes>3</actual-notes>" +
    "<normal-notes>2</normal-notes><normal-type>eighth</normal-type>" +
    "<normal-dot/></time-modification>" +
    "<stem>up</stem><staff>2</staff>" +
    "<notations><tied type=\"start\"/>" +
    "<slur type=\"start\"/><slur type=\"start\" number=\"2\"/>" +
    "<tuplet type=\"start\" number=\"1\" bracket=\"yes\" show-number=\"actual\">" +
    "<tuplet-actual><tuplet-number>3</tuplet-number>" +
    "<tuplet-type>eighth</tuplet-type></tuplet-actual>" +
    "<tuplet-normal><tuplet-number>2</tuplet-number>" +
    "<tuplet-type>eighth</tuplet-type></tuplet-normal></tuplet>" +
    "<ornaments><accidental-mark>sharp</accidental-mark>" +
    "<wavy-line type=\"start\"/><tremolo type=\"single\">2</tremolo>" +
    "<trill-mark/></ornaments>" +
    "<arpeggiate number=\"1\" direction=\"up\"/>" +
    "<non-arpeggiate type=\"bottom\" number=\"1\"/>" +
    "<accidental-mark>flat</accidental-mark>" +
    "<glissando type=\"start\">gliss.</glissando>" +
    "<other-notation>custom</other-notation>" +
    "<dynamics><mf/><f/></dynamics><mystery/>" +
    "</notations>" +
    "<lyric number=\"1\"><syllabic>begin</syllabic><text>la</text>" +
    "<elision>_</elision><extend/></lyric>" +
    "<lyric number=\"2\"><syllabic>single</syllabic><text>lo</text>" +
    "<extend type=\"stop\"/></lyric>" +
    "<play><ipa>la</ipa><semi-pitched>high</semi-pitched></play>" +
    "</note>" +
    "<note><grace slash=\"yes\"/><pitch><step>E</step><octave>4</octave></pitch>" +
    "<type>eighth</type><dot/></note>" +
    "<note><duration>2</duration><type>quarter</type></note>" +
    "<note><rest><display-step>B</display-step>" +
    "<display-octave>4</display-octave></rest><duration>2</duration>" +
    "<voice>1</voice><type>quarter</type><staff>2</staff></note>" +
    "<barline location=\"left\"><fermata/><segno/><coda/><wavy-line/>" +
    "<ending number=\"1\" type=\"start\">1.</ending>" +
    "<repeat direction=\"forward\" after-jump=\"yes\"/></barline>" +
    "<barline><repeat direction=\"backward\" times=\"3\"/></barline>" +
    "</measure>" +
    "<measure number=\"2\"></measure>" +
    "</part>" +
    "<part id=\"P2\"><measure number=\"1\">" +
    "<direction><direction-type><words>pan</words></direction-type>" +
    "<sound pan=\"45\" tempo=\"90\"/></direction>" +
    "<direction><direction-type><words>tempo</words></direction-type>" +
    "<sound tempo=\"120\"/></direction>" +
    "<sound><midi-instrument id=\"P2-I1\"/></sound>" +
    "<note><pitch><step>G</step><octave>3</octave></pitch>" +
    "<duration>4</duration></note>" +
    "</measure></part>" +
    "</score-partwise>"
  let (project, report) = @convert.import_musicxml(xml)
  @debug.assert_eq(project.notes.length() >= 3, true)
  let (out, _) = @convert.export_musicxml(project)
  for
    needle in [
      "<senza-misura/>", "<dashes", "fine=\"yes\"", "<numeral>", "<tuplet-actual>",
      "<non-arpeggiate", "<accidental-mark>", "<other-notation>", "after-jump=\"yes\"",
      "<fermata/>", "<segno/>", "<coda/>", "<wavy-line", "keyboard.piano", "<part-abbreviation>",
    ] {
    @debug.assert_eq(
      if contains_xml(out, needle) {
        needle
      } else {
        ""
      },
      needle,
    )
  }
  let mut dropped_text = ""
  for item in report.dropped {
    dropped_text = dropped_text + item + ";"
  }
  @debug.assert_eq(contains_xml(dropped_text, "attributes element"), true)
}

///|
test "musicxml kitchen sink export" {
  let mut project = @ir.Project::empty("Sink")
  let note = @ir.Note::new(
    id="n1",
    track="Piano",
    start=@ir.Rational::from_int(0),
    duration=@ir.Rational::new(1, 3),
    spelled="C4",
    midi=60,
    velocity=90,
    lyric="la",
  )
  let note2 = @ir.Note::new(
    id="n2",
    track="Piano",
    start=@ir.Rational::new(1, 3),
    duration=@ir.Rational::new(1, 3),
    spelled="D4",
    midi=62,
  )
  let note3 = @ir.Note::new(
    id="n3",
    track="Piano",
    start=@ir.Rational::new(2, 3),
    duration=@ir.Rational::new(10, 3),
    spelled="E4",
    midi=64,
  )
  project = {
    ..project,
    bpm: 90.0,
    notes: [note, note2, note3],
    entities: [
      {
        id: "t1",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Piano",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("staves", "2"),
          ("abbreviation", "Pno."),
          ("instrument", "Piano"),
          ("instrument-sound", "keyboard.piano"),
          ("pan", "wide"),
        ],
      },
      {
        id: "b1",
        plane: @ir.Plane::Presentation,
        kind: "beam",
        label: "g",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(1),
        attrs: [("notes", "n1,n2,n3")],
      },
      {
        id: "d1",
        plane: @ir.Plane::Annotation,
        kind: "dynamics",
        label: "subito",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("other", "subito"), ("track", "Piano")],
      },
      {
        id: "w1",
        plane: @ir.Plane::Annotation,
        kind: "wedge",
        label: "crescendo",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("number", "1"), ("spread", "10"), ("track", "Piano")],
      },
      {
        id: "p1",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "sustain",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("state", "change"),
          ("line", "yes"),
          ("sign", "yes"),
          ("track", "Piano"),
        ],
      },
      {
        id: "tm1",
        plane: @ir.Plane::Annotation,
        kind: "tempo-mark",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("parentheses", "yes"), ("track", "Piano")],
      },
      {
        id: "os1",
        plane: @ir.Plane::Presentation,
        kind: "octave-shift",
        label: "up",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("number", "1"), ("size", "8"), ("track", "Piano")],
      },
      {
        id: "pv1",
        plane: @ir.Plane::Performance,
        kind: "principal-voice",
        label: "start",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("symbol", "Hauptstimme"), ("track", "Piano")],
      },
      {
        id: "ac1",
        plane: @ir.Plane::Performance,
        kind: "accordion-registration",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("high", "yes"),
          ("middle", "2"),
          ("low", "yes"),
          ("track", "Piano"),
        ],
      },
      {
        id: "da1",
        plane: @ir.Plane::Annotation,
        kind: "dashes",
        label: "start",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("number", "1"), ("track", "Piano")],
      },
      {
        id: "fb1",
        plane: @ir.Plane::Annotation,
        kind: "figured-bass",
        label: "6,4",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("parentheses", "yes"), ("track", "Piano")],
      },
      {
        id: "ch1",
        plane: @ir.Plane::Structure,
        kind: "chord",
        label: "C",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("root", "C"),
          ("root-alter", "1"),
          ("numeral-root", "1"),
          ("numeral-alter", "-1"),
          ("harmony-kind", "major"),
          ("kind-use-symbols", "yes"),
          ("bass", "E"),
          ("bass-alter", "-1"),
          ("degrees", "9:1:add"),
          ("staff", "1"),
          ("track", "Piano"),
        ],
      },
      {
        id: "bl1",
        plane: @ir.Plane::Presentation,
        kind: "barline",
        label: "light-heavy",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("style", "light-heavy"),
          ("fermata", "yes"),
          ("segno", "yes"),
          ("coda", "yes"),
          ("wavy-line", "yes"),
          ("repeat", "backward"),
          ("times", "2"),
          ("after-jump", "yes"),
          ("track", "Piano"),
        ],
      },
      {
        id: "r1",
        plane: @ir.Plane::Presentation,
        kind: "rest",
        label: "whole",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(4),
        attrs: [
          ("voice", "1"),
          ("staff", "2"),
          ("type", "whole"),
          ("display-step", "B"),
          ("display-octave", "4"),
          ("track", "Piano"),
        ],
      },
      {
        id: "nn1",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::new(1, 3),
        attrs: [
          ("note", "n1"),
          ("track", "Piano"),
          ("voice", "1"),
          ("staff", "2"),
          ("ornaments", "wavy-line:start,tremolo:single:2,custom:xyz"),
          ("lyric-elision", "_"),
          ("lyric2", "lo"),
          ("lyric2-extend", "stop"),
          ("play-semi-pitched", "high"),
        ],
      },
    ],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.9,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(4),
        param: "volume",
        value: 0.2,
        interp: "linear",
      },
    ],
  }
  let (xml, _) = @convert.export_musicxml(project)
  for
    needle in [
      "<beam number=\"1\">begin</beam>", "<beam number=\"1\">continue</beam>", "<other-dynamics>subito</other-dynamics>",
      "spread=\"10\"", "<pedal type=\"change\"", "<octave-shift", "<principal-voice",
      "<accordion-registration>", "<dashes", "<figured-bass", "<numeral>", "use-symbols=\"yes\"",
      "<degree>", "<staff>1</staff>", "after-jump=\"yes\"", "<display-step>B</display-step>",
      "<wavy-line type=\"start\"/>", "<tremolo type=\"single\">2</tremolo>", "<elision>_</elision>",
    ] {
    @debug.assert_eq(
      if contains_xml(xml, needle) {
        needle
      } else {
        ""
      },
      needle,
    )
  }
}

///|
test "musicxml automation diminuendo" {
  let mut project = @ir.Project::empty("Dim")
  project = {
    ..project,
    notes: [
      @ir.Note::new(
        id="n1",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="C4",
        midi=60,
      ),
    ],
    automation: [
      {
        at: @ir.Rational::from_int(0),
        param: "volume",
        value: 0.9,
        interp: "linear",
      },
      {
        at: @ir.Rational::from_int(4),
        param: "volume",
        value: 0.2,
        interp: "linear",
      },
    ],
  }
  let (xml, _) = @convert.export_musicxml(project)
  @debug.assert_eq(contains_xml(xml, "wedge type=\"diminuendo\""), true)
}

///|
test "musicxml coverage corners import" {
  let (project, report) = @convert.import_musicxml(
    "<score-partwise><movement-title>&apos;&#x50;&#x05;&#x110000;</movement-title>" +
    "<part-list><score-part id = \"P1\" ><part-name></part-name></score-part></part-list>" +
    "<part id=\"P1\">" +
    "<measure number=\"1\">" +
    "<attributes><staves>1</staves><staves>2</staves>" +
    "<time><beats>3+2</beats><beat-type>4</beat-type></time></attributes>" +
    "<direction><direction-type><dynamics><sf/></dynamics></direction-type></direction>" +
    "<direction><direction-type><segno>segno1</segno><mystery/>" +
    "</direction-type></direction>" +
    "<harmony><root><root-step>B</root-step></root><kind>diminished</kind></harmony>" +
    "<harmony><root><root-step>C</root-step></root></harmony>" +
    "<note color=\"red\"><pitch><step>C</step><octave>4</octave></pitch>" +
    "<duration>7</duration><type>quarter</type><dot/><dot/></note>" +
    "<note><chord/><pitch><step>E</step><octave>4</octave></pitch>" +
    "<duration>14</duration><type>half</type></note>" +
    "<note><pitch><step>D</step><octave>4</octave></pitch>" +
    "<type>weird</type></note>" +
    "</measure>" +
    "<measure number=\"2\" implicit=\"yes\"></measure>" +
    "</part></score-partwise>",
  )
  @debug.assert_eq(project.notes.length(), 3)
  let mut dropped_text = ""
  for item in report.dropped {
    dropped_text = dropped_text + item + ";"
  }
  @debug.assert_eq(
    contains_xml(dropped_text, "presentation attribute: color"),
    true,
  )
  @debug.assert_eq(contains_xml(dropped_text, "direction-type: mystery"), true)
  // Unterminated constructs inside an element.
  for
    text in [
      "<score-partwise><part-list/></score-partwise", "<score-partwise><!-- open",
      "<score-partwise><?pi open",
    ] {
    let (_, _) = @convert.import_musicxml(text)
  }
}

///|
test "musicxml coverage corners export" {
  let mut project = @ir.Project::empty("Corners")
  project = {
    ..project,
    notes: [
      @ir.Note::new(
        id="a",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::new(1, 99991),
        spelled="C4",
        midi=60,
      ),
      @ir.Note::new(
        id="b",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(4),
        spelled="E4",
        midi=64,
      ),
      @ir.Note::new(
        id="c",
        track="Main",
        start=@ir.Rational::from_int(4),
        duration=@ir.Rational::from_int(1),
        spelled="G4",
        midi=67,
      ),
    ],
    entities: [
      {
        id: "g1",
        plane: @ir.Plane::Presentation,
        kind: "part-group",
        label: "Group",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("first-index", "0"),
          ("last-index", "0"),
          ("abbreviation", "Grp."),
          ("symbol", "bracket"),
          ("barline", "yes"),
        ],
      },
      {
        id: "t1",
        plane: @ir.Plane::Sound,
        kind: "track",
        label: "Main",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("abbreviation", "M."), ("instrument", "Piano")],
      },
      {
        id: "nn1",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [
          ("note", "b"),
          ("track", "Main"),
          ("tuplet-actual", "3"),
          ("tuplet-normal", "2"),
          ("ornaments", "custom:xyz:abc"),
        ],
      },
      {
        id: "nn2",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [
          ("note", "b"),
          ("track", "Main"),
          ("ornaments", "custom:xyz:abc"),
        ],
      },
      {
        id: "nn3",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(1),
        attrs: [
          ("note", "c"),
          ("track", "Main"),
          ("tuplet-actual", "many"),
          ("tuplet-normal", "2"),
        ],
      },
      {
        id: "beam1",
        plane: @ir.Plane::Presentation,
        kind: "beam",
        label: "g",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(1),
        attrs: [("notes", "c")],
      },
      {
        id: "ck1",
        plane: @ir.Plane::Presentation,
        kind: "clef-key",
        label: "alto",
        start: @ir.Rational::from_int(2),
        duration: @ir.Rational::from_int(0),
        attrs: [("clef", "C"), ("fifths", "1"), ("track", "Main")],
      },
      {
        id: "ck2",
        plane: @ir.Plane::Presentation,
        kind: "clef-key",
        label: "bass",
        start: @ir.Rational::from_int(3),
        duration: @ir.Rational::from_int(0),
        attrs: [("clef", "F"), ("fifths", "-1"), ("track", "Main")],
      },
      {
        id: "cl1",
        plane: @ir.Plane::Presentation,
        kind: "clef",
        label: "G",
        start: @ir.Rational::from_int(2),
        duration: @ir.Rational::from_int(0),
        attrs: [
          ("sign", "G"),
          ("line", "2"),
          ("octave-change", "-1"),
          ("track", "Main"),
        ],
      },
      {
        id: "pd1",
        plane: @ir.Plane::Performance,
        kind: "pedal",
        label: "sustain",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("state", "down"), ("sign", "yes"), ("track", "Main")],
      },
      {
        id: "dm1",
        plane: @ir.Plane::Performance,
        kind: "direction-mark",
        label: "damp",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("type", "start"), ("track", "Main")],
      },
      {
        id: "fb1",
        plane: @ir.Plane::Annotation,
        kind: "figured-bass",
        label: "6#",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("track", "Main")],
      },
      {
        id: "rp1",
        plane: @ir.Plane::Structure,
        kind: "repeat",
        label: "section",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("track", "Main")],
      },
      {
        id: "r1",
        plane: @ir.Plane::Presentation,
        kind: "rest",
        label: "quarter",
        start: @ir.Rational::from_int(1),
        duration: @ir.Rational::from_int(1),
        attrs: [("voice", "1"), ("type", "quarter"), ("track", "Main")],
      },
      {
        id: "long1",
        plane: @ir.Plane::Structure,
        kind: "section",
        label: "long",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(12),
        attrs: [("track", "Main")],
      },
      {
        id: "neg1",
        plane: @ir.Plane::Annotation,
        kind: "words",
        label: "before",
        start: @ir.Rational::new(-1, 7),
        duration: @ir.Rational::from_int(0),
        attrs: [("track", "Main")],
      },
    ],
    tempo_map: [{ at: @ir.Rational::from_int(0), bpm: 132.0, }],
    meter_map: [{ at: @ir.Rational::from_int(0), beats: 3, unit: 4, }],
  }
  let (xml, report) = @convert.export_musicxml(project)
  for
    needle in [
      "<group-abbreviation>Grp.</group-abbreviation>", "<part-abbreviation>M.</part-abbreviation>",
      "<custom>xyz:abc</custom>", "<clef-octave-change>-1</clef-octave-change>",
      "<suffix>#</suffix>", "<repeat direction=\"backward\"/>", "<per-minute>132</per-minute>",
      "<beats>3</beats>",
    ] {
    @debug.assert_eq(
      if contains_xml(xml, needle) {
        needle
      } else {
        ""
      },
      needle,
    )
  }
  let mut dropped_text = ""
  for item in report.transformed {
    dropped_text = dropped_text + item + ";"
  }
  @debug.assert_eq(
    contains_xml(dropped_text, "rounded to the divisions grid"),
    true,
  )
}

///|
test "musicxml coverage corners two" {
  let (project, _) = @convert.import_musicxml(
    "<score-partwise><movement-title>&#x68;</movement-title>" +
    "<part-list><score-part id=\"P1\"><part-name>Main</part-name></score-part></part-list>" +
    "<part id=\"P1\"><measure number=\"1\">" +
    "<direction><direction-type><dynamics><fp/></dynamics></direction-type></direction>" +
    "<harmony><root><root-step>G</root-step></root><kind>dominant</kind></harmony>" +
    "<harmony><root><root-step>C</root-step></root><kind>major-seventh</kind></harmony>" +
    "<harmony><root><root-step>D</root-step></root><kind>minor-seventh</kind></harmony>" +
    "<note><pitch><step>C</step><octave>4</octave></pitch>" +
    "<duration>1680</duration><type>half</type><dot/><dot/></note>" +
    "</measure></part></score-partwise>",
  )
  @debug.assert_eq(project.notes.length(), 1)
  // Export corners: measure entities with a long entity
  // beyond them, same-start notes, meter map only,
  // staff entity clefs, repeat without duration.
  let mut out_project = @ir.Project::empty("Corners2")
  out_project = {
    ..out_project,
    notes: [
      @ir.Note::new(
        id="a",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::new(7, 2),
        spelled="C4",
        midi=60,
      ),
      @ir.Note::new(
        id="b",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="E4",
        midi=64,
      ),
      @ir.Note::new(
        id="c",
        track="Main",
        start=@ir.Rational::from_int(4),
        duration=@ir.Rational::new(1, 3),
        spelled="G4",
        midi=67,
      ),
    ],
    entities: [
      {
        id: "m1",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "1",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("track", "Main"), ("number", "1")],
      },
      {
        id: "long1",
        plane: @ir.Plane::Structure,
        kind: "section",
        label: "long",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(9),
        attrs: [("track", "Main")],
      },
      {
        id: "nn1",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::new(1, 3),
        attrs: [
          ("note", "c"),
          ("track", "Main"),
          ("voice", "2"),
          ("staff", "2"),
          ("tuplet-actual", "3"),
          ("tuplet-normal", "2"),
          ("ornaments", "custom:xyz:abc"),
        ],
      },
      {
        id: "st1",
        plane: @ir.Plane::Presentation,
        kind: "staff",
        label: "lower",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("clef", "F"), ("track", "Main")],
      },
      {
        id: "ck1",
        plane: @ir.Plane::Presentation,
        kind: "clef-key",
        label: "treble",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("clef", "G"), ("fifths", "0"), ("track", "Main")],
      },
      {
        id: "pr1",
        plane: @ir.Plane::Presentation,
        kind: "print",
        label: "page",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(0),
        attrs: [("blank-page", "1"), ("track", "Main")],
      },
      {
        id: "rp1",
        plane: @ir.Plane::Structure,
        kind: "repeat",
        label: "section",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(0),
        attrs: [("track", "Main")],
      },
    ],
    meter_map: [{ at: @ir.Rational::from_int(0), beats: 3, unit: 4, }],
  }
  let (xml, _) = @convert.export_musicxml(out_project)
  @debug.assert_eq(contains_xml(xml, "<custom>xyz:abc</custom>"), true)
  @debug.assert_eq(contains_xml(xml, "blank-page=\"1\""), true)
}

///|
test "musicxml coverage corners three" {
  let mut project = @ir.Project::empty("Corners3")
  project = {
    ..project,
    notes: [
      @ir.Note::new(
        id="g",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::new(1, 2),
        spelled="D4",
        midi=62,
      ),
      @ir.Note::new(
        id="a",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
      @ir.Note::new(
        id="b",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(2),
        spelled="E4",
        midi=64,
      ),
      @ir.Note::new(
        id="c",
        track="Main",
        start=@ir.Rational::from_int(2),
        duration=@ir.Rational::from_int(1),
        spelled="G3",
        midi=55,
      ),
    ],
    entities: [
      {
        id: "nng",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::new(1, 2),
        attrs: [("note", "g"), ("track", "Main"), ("grace", "yes")],
      },
      {
        id: "nnb",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(2),
        attrs: [
          ("note", "b"),
          ("track", "Main"),
          ("chord", "yes"),
          ("notehead", "x"),
          ("notehead-filled", "no"),
          ("notehead-parentheses", "yes"),
        ],
      },
      {
        id: "nnc",
        plane: @ir.Plane::Presentation,
        kind: "note-notation",
        label: "",
        start: @ir.Rational::from_int(2),
        duration: @ir.Rational::from_int(1),
        attrs: [
          ("note", "c"),
          ("track", "Main"),
          ("voice", "2"),
          ("staff", "2"),
        ],
      },
      {
        id: "st1",
        plane: @ir.Plane::Presentation,
        kind: "staff",
        label: "alto",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(0),
        attrs: [("clef", "C"), ("track", "Main")],
      },
    ],
  }
  let (xml, _) = @convert.export_musicxml(project)
  @debug.assert_eq(contains_xml(xml, "filled=\"no\""), true)
  @debug.assert_eq(contains_xml(xml, "parentheses=\"yes\""), true)
  @debug.assert_eq(contains_xml(xml, "<staff>2</staff>"), true)
}

///|
test "musicxml same start ordering" {
  // Many notes at one beat, grace and chord tones mixed,
  // so the sort comparator sees every combination.
  let mut project = @ir.Project::empty("Order")
  let notes : Array[@ir.Note] = []
  let entities : Array[@ir.Entity] = []
  for i in 0..<24 {
    let id = "n\{i}"
    notes.push(
      @ir.Note::new(
        id~,
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60 + i % 12,
      ),
    )
    let attrs : Array[(String, String)] = [("note", id), ("track", "Main")]
    if i % 3 == 0 {
      attrs.push(("grace", "yes"))
    }
    if i % 3 == 1 {
      attrs.push(("chord", "yes"))
    }
    entities.push({
      id: "nn\{i}",
      plane: @ir.Plane::Presentation,
      kind: "note-notation",
      label: "",
      start: @ir.Rational::from_int(0),
      duration: @ir.Rational::from_int(1),
      attrs,
    })
  }
  project = { ..project, notes, entities, }
  let (xml, _) = @convert.export_musicxml(project)
  @debug.assert_eq(contains_xml(xml, "<grace/>"), true)
}

///|
test "musicxml hex digits and harmony kinds" {
  let mut xml = "<score-partwise><movement-title>&#x0;&#x1;&#x2;&#x3;&#x4;&#x5;&#x6;&#x7;&#x8;&#x9;&#xa;&#xb;&#xc;&#xd;&#xe;&#xf;</movement-title>" +
    "<part-list><score-part id=\"P1\"><part-name>Main</part-name></score-part></part-list>" +
    "<part id=\"P1\"><measure number=\"1\">"
  for
    kind in [
      "major", "minor", "augmented", "diminished", "dominant", "major-seventh", "minor-seventh",
      "diminished-seventh", "augmented-seventh", "half-diminished", "major-minor",
      "major-sixth", "minor-sixth", "dominant-ninth", "major-ninth", "minor-ninth",
      "dominant-11th", "major-11th", "minor-11th", "dominant-13th", "major-13th",
      "minor-13th", "suspended-second", "suspended-fourth", "Neapolitan", "Italian",
      "French", "German", "pedal", "power", "Tristan", "other", "custom-kind",
    ] {
    xml = xml +
      "<harmony><root><root-step>C</root-step></root><kind>" +
      kind +
      "</kind></harmony>"
  }
  xml = xml +
    "<note><pitch><step>C</step><octave>4</octave></pitch>" +
    "<duration>1</duration></note></measure></part></score-partwise>"
  let (project, _) = @convert.import_musicxml(xml)
  @debug.assert_eq(project.notes.length(), 1)
}

///|
test "musicxml same start ordering reversed" {
  let mut project = @ir.Project::empty("Order2")
  let notes : Array[@ir.Note] = []
  let entities : Array[@ir.Entity] = []
  for i in 0..<24 {
    let id = "n\{i}"
    notes.push(
      @ir.Note::new(
        id~,
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60 + i % 12,
      ),
    )
    let attrs : Array[(String, String)] = [("note", id), ("track", "Main")]
    if i % 3 == 0 {
      attrs.push(("chord", "yes"))
    }
    if i % 3 == 1 {
      attrs.push(("grace", "yes"))
    }
    entities.push({
      id: "nn\{i}",
      plane: @ir.Plane::Presentation,
      kind: "note-notation",
      label: "",
      start: @ir.Rational::from_int(0),
      duration: @ir.Rational::from_int(1),
      attrs,
    })
  }
  project = { ..project, notes, entities, }
  let (xml, _) = @convert.export_musicxml(project)
  @debug.assert_eq(contains_xml(xml, "<chord/>"), true)
}

///|
test "musicxml voice ordering" {
  let mut project = @ir.Project::empty("Voices")
  let notes : Array[@ir.Note] = []
  let entities : Array[@ir.Entity] = []
  for i in 0..<24 {
    let id = "n\{i}"
    notes.push(
      @ir.Note::new(
        id~,
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60 + i % 12,
      ),
    )
    entities.push({
      id: "nn\{i}",
      plane: @ir.Plane::Presentation,
      kind: "note-notation",
      label: "",
      start: @ir.Rational::from_int(0),
      duration: @ir.Rational::from_int(1),
      attrs: [("note", id), ("track", "Main"), ("voice", "\{24 - i}")],
    })
  }
  project = { ..project, notes, entities, }
  let (xml, _) = @convert.export_musicxml(project)
  @debug.assert_eq(contains_xml(xml, "<voice>1</voice>"), true)
}

///|
test "musicxml overlapping and empty measures" {
  // Measure entities that overlap: a note inside both
  // measures is written in both, and a note crossing the
  // inner barline is split there.
  let mut project = @ir.Project::empty("Overlap")
  project = {
    ..project,
    notes: [
      @ir.Note::new(
        id="x",
        track="Main",
        start=@ir.Rational::from_int(5),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
      @ir.Note::new(
        id="y",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(10),
        spelled="D4",
        midi=62,
      ),
    ],
    entities: [
      {
        id: "m1",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "1",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(12),
        attrs: [("track", "Main"), ("number", "1")],
      },
      {
        id: "m2",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "2",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(4),
        attrs: [("track", "Main"), ("number", "2")],
      },
    ],
  }
  let (xml, _) = @convert.export_musicxml(project)
  let mut x_count = 0
  for _ in xml.split("id=\"x\"") {
    x_count = x_count + 1
  }
  @debug.assert_eq(x_count, 3)
  @debug.assert_eq(contains_xml(xml, "<measure number=\"2\">"), true)
  // A zero-length measure between two measures does not
  // split a crossing note twice at the same barline.
  let mut empty = @ir.Project::empty("EmptyMeasure")
  empty = {
    ..empty,
    notes: [
      @ir.Note::new(
        id="z",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(8),
        spelled="C4",
        midi=60,
      ),
    ],
    entities: [
      {
        id: "m1",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "1",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(4),
        attrs: [("track", "Main"), ("number", "1")],
      },
      {
        id: "m2",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "2",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(0),
        attrs: [("track", "Main"), ("number", "2")],
      },
      {
        id: "m3",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "3",
        start: @ir.Rational::from_int(4),
        duration: @ir.Rational::from_int(4),
        attrs: [("track", "Main"), ("number", "3")],
      },
    ],
  }
  let (empty_xml, _) = @convert.export_musicxml(empty)
  let mut z_count = 0
  for _ in empty_xml.split("id=\"z\"") {
    z_count = z_count + 1
  }
  @debug.assert_eq(z_count, 2)
  @debug.assert_eq(contains_xml(empty_xml, "<measure number=\"2\">"), true)
  // A measure with a negative duration is written as
  // given, with generated measures after it.
  let mut negative = @ir.Project::empty("NegativeMeasure")
  negative = {
    ..negative,
    notes: [
      @ir.Note::new(
        id="w",
        track="Main",
        start=@ir.Rational::from_int(0),
        duration=@ir.Rational::from_int(1),
        spelled="C4",
        midi=60,
      ),
    ],
    entities: [
      {
        id: "m1",
        plane: @ir.Plane::Presentation,
        kind: "measure",
        label: "1",
        start: @ir.Rational::from_int(0),
        duration: @ir.Rational::from_int(-1),
        attrs: [("track", "Main"), ("number", "1")],
      },
    ],
  }
  let (negative_xml, _) = @convert.export_musicxml(negative)
  @debug.assert_eq(contains_xml(negative_xml, "<measure number=\"1\">"), true)
}
