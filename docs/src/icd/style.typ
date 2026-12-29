// The look of the reference part of the ICD (reference.typ, which `sen generate typst` writes and which imports this
// file): what Sen's own style.typ defines, in the TALOS style of submodules/talos-style. Written here: when a new version
// of Sen uses a name that is not here, add it.

#import "/submodules/talos-style/pdf/talos.typ": colour, mono-font, panel, weight-text, weight-title

// A colour for each kind of type, as in the browsable reference (docs/sen/reference/browse.css)
#let KIND-COLOUR = (
  classes:      colour.blue,
  structures:   colour.cyan,
  enumerations: color.mix(colour.blue, colour.red),
  sequences:    colour.amber,
  variants:     colour.red,
  quantities:   color.mix(colour.cyan, colour.amber),
  aliases:      colour.soft,
  optionals:    colour.neutral,
)
#let kind-of(k) = KIND-COLOUR.at(k, default: colour.soft)

#let MONO = mono-font

#let COL-NAME = 4.1cm
#let COL-TYPE = 3.7cm
#let COL-FLAGS = 1.9cm

// An identifier is one long word and will not break on its own. Offering a
// break at each camelCase boundary lets it wrap inside its column instead of
// widening the table or running off the page.
#let mono(s) = {
  set text(font: MONO, size: 8pt)
  s
}
// A wrapper type is one line of the language, so the page shows that line rather than
// describing it in prose. Same shape and the same colours as the html explorer, so a
// reader who uses both sees one visual language.
#let kw(s) = text(fill: colour.blue, s)
#let lit(s) = text(fill: rgb("#a8e6b8"), s)
#let declared(body) = panel(
  above: 4pt,
  below: 8pt,
  inset: (x: 7pt, y: 5pt),
  {
    set text(font: MONO, size: 8.5pt)
    body
  },
)

// The current section's colour, set by the generated content as each section
// opens. A state rather than an argument, because the show rule that draws the
// heading rule cannot be passed one.
#let section-colour = state("section-colour", colour.line)
#let section(name, kind) = {
  section-colour.update(kind-of(kind))
  heading(level: 3, name)
}

// A small coloured chip carrying the kind. Information, not ornament: it says
// at a glance what a reader would otherwise have to infer from the tables.
#let chip(kind, wording) = box(
  inset: (x: 4pt, y: 1.5pt), outset: (y: 1pt), radius: 99pt,
  fill: kind-of(kind).transparentize(84%),
  text(7pt, weight: weight-title, fill: kind-of(kind), wording),
)

// Justification is right for prose and wrong in a narrow cell, where it opens
// rivers. Tables set ragged-right.
#let sen-table(..args) = block(above: 8pt, below: 10pt, context {
  set par(justify: false)
  let c = section-colour.get()
  table(
    stroke: (x, y) => (bottom: if y == 0 { 0.8pt + c } else { 0.4pt + colour.line }),
    inset: (x: 6pt, y: 4pt),
    align: left + top,
    ..args,
  )
})

#let facts(body) = block(above: 3pt, below: 7pt, text(8pt, fill: colour.soft, body))

// Full measure, by preference: the narrower prose column was tried and the
// wider one reads better here, where a description sits directly above the
// table it introduces and the eye travels between them.
#let prose(body) = block(above: 2pt, below: 7pt, body)
#let legend(body) = block(above: 2pt, below: 8pt,
  text(7.5pt, fill: colour.soft, body))

// For tables whose first row is not a header
#let no-header(doc) = {
  show table.cell.where(y: 0): set text(fill: colour.ink, weight: weight-text)
  doc
}

// The class hierarchy, in the spirit of the OMT object class structure table:
// what inherits from what, at a glance, before any of the detail. Indentation
// rather than the standard's nested columns, because four levels of nesting in
// columns leaves the deepest names a few centimetres wide.
#let hierarchy(..rows) = block(above: 6pt, below: 14pt, {
  show: no-header
  set par(justify: false)
  set text(8.5pt)
  table(
    columns: (1fr, auto),
    stroke: none,
    inset: (x: 4pt, y: 2.4pt),
    align: (left + top, right + top),
    ..rows.pos().map(((branch, name, lbl)) => (
      {
        // The connectors must be monospace or the levels do not line up.
        text(font: MONO, size: 8pt, fill: colour.soft, branch)
        name
      },
      context text(fill: colour.soft, str(query(lbl).first().location().page())),
    )).flatten(),
  )
})

// What the model is made of, before any of it: one row per package, its size
// broken down by kind, and where it starts.
#let packages(ncols, head, ..rows) = block(above: 6pt, below: 14pt, {
  set par(justify: false)
  // Ten columns: at the body size the headers touch. They are short words and
  // read fine a point smaller, which is cheaper than abbreviating them.
  set text(7.5pt)
  table(
    // The name column takes what it needs; the counts are narrow and equal.
    columns: (auto,) + (auto,) * (ncols - 1),
    inset: (x: 7pt, y: 3.5pt),
    align: (col, _) => if col == 0 { left } else { right },
    ..head, ..rows.pos().flatten(),
  )
})

// ---- navigation ----------------------------------------------------------

// The print equivalent of the html tree: every type in the section, one line
// each, with the page it is on. Dot leaders because a reader scans across.
#let summary(..rows) = block(above: 6pt, below: 14pt, {
  show: no-header
  set par(justify: false)
  set text(8pt)
  table(
    columns: (auto, 1fr, auto),
    stroke: none,
    inset: (x: 4pt, y: 2.6pt),
    align: (left + top, left + top, right + top),
    ..rows.pos().map(((name, desc, lbl)) => (
      name,
      text(fill: colour.soft, desc),
      // A label's page is only knowable after layout, hence context.
      context text(fill: colour.soft, str(query(lbl).first().location().page())),
    )).flatten(),
  )
})

// A long enumeration is a narrow list. Running it down one side of the page
// wastes three quarters of the width, so flow it into columns.
#let enum-columns(n, ..rows) = block(above: 8pt, below: 10pt, {
  show: no-header
  set par(justify: false)
  set text(8.5pt)
  let pairs = rows.pos()
  let inner(w) = table(
    columns: w,
    stroke: none,
    inset: (x: 4pt, y: 2.2pt),
    fill: (_, y) => if calc.odd(y) { white.transparentize(95%) },
    align: (left, right),
    ..pairs.flatten(),
  )
  if n == 1 {
    // One column means the names are long, not that the table should span the
    // page: stretched, the value strands itself at the right margin two hundred
    // millimetres from the name it belongs to. Hug the content instead.
    inner((auto, auto))
  } else {
    // A right-aligned value at the edge of a balanced column sits against the
    // next column's first character and reads as overlap. The gutter has to
    // clear the widest value, not merely separate the boxes.
    columns(n, gutter: 26pt, inner((1fr, auto)))
  }
})

// The search equivalent: every type, alphabetical, with its page number.
#let index-of(..entries) = {
  set text(6.8pt)
  set par(justify: false)
  columns(3, gutter: 16pt, {
    for (name, lbl) in entries.pos() {
      block(above: 0pt, below: 4pt, {
        name
        h(1fr)
        context text(fill: colour.soft, str(query(lbl).first().location().page()))
      })
    }
  })
}

// Applied by the document so a user replacing this file cannot silently lose
// the page furniture.
// TYPOGRAPHY applies to the whole document, user pages included: one look.
#let apply-text-rules(doc) = {
  show heading.where(level: 2): it => {
    block(above: 18pt, below: 9pt, {
      it
      v(-7pt)
      context line(length: 100%, stroke: 1.2pt + section-colour.get())
    })
  }
  // A type heading alone did not separate entries strongly enough. A rule the
  // full width of the page above it makes each type a visible band.
  show heading.where(level: 4): it => block(above: 18pt, below: 6pt, width: 100%, {
    context line(length: 100%, stroke: 0.7pt + section-colour.get().transparentize(55%))
    v(3pt)
    text(11.5pt, weight: weight-title, font: MONO, it.body)
  })
  doc
}

// PAGE BREAKING is scoped to the generated reference only. Applying it globally
// gave a user's own "== Acronyms" a page break they never asked for: a style
// rule that changes layout must not reach into pages the user wrote.
#let reference-layout(doc) = {
  // A package starts a page. A kind section does not: breaking on both left a
  // package opener alone on a page with one line under it, and the coloured
  // rule already separates the sections plainly enough.
  show heading.where(level: 1): it => { pagebreak(weak: true); it }
  show heading.where(level: 2): it => { pagebreak(weak: true); it }
  doc
}
