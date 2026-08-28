// Preamble approximating LaTeX `article` at 10pt on US Letter, which is what
// most single-column preprints in this area look like. arXiv applies its own
// identifier stamp to the left margin at submission time; it is deliberately
// absent here.
#let paper(
  title: "",
  authors: (),
  abstract: [],
  keywords: none,
  body,
) = {
  set document(title: title, author: authors.map(a => a.name))
  set page(
    paper: "us-letter",
    margin: (x: 1.55in, y: 1.15in),
    numbering: "1",
    number-align: center,
  )
  set text(font: "New Computer Modern", size: 10pt, lang: "en")
  set par(justify: true, leading: 0.58em, spacing: 0.58em, first-line-indent: 1.5em)
  set heading(numbering: "1.1")

  // LaTeX article: \section is \Large\bfseries, \subsection is \large\bfseries
  show heading.where(level: 1): it => {
    v(1.5em, weak: true)
    set text(size: 13pt, weight: "bold")
    set par(first-line-indent: 0em)
    block(width: 100%, below: 0.55em, it)
  }
  show heading.where(level: 2): it => {
    v(1.1em, weak: true)
    set text(size: 11pt, weight: "bold")
    set par(first-line-indent: 0em)
    block(width: 100%, below: 0.4em, it)
  }
  show figure.caption: set text(size: 9pt)
  // full-width block, so a narrow table cannot ride up beside a heading
  show figure: it => block(width: 100%, above: 1.5em, below: 1.3em,
                           breakable: false, align(center, it))
  set table(stroke: none, inset: (x: 0.55em, y: 0.4em))
  show raw: set text(font: "DejaVu Sans Mono", size: 8.6pt)

  // ---- title block ----
  v(0.2in)
  align(center)[
    #set par(justify: false, first-line-indent: 0em, leading: 0.5em)
    #text(size: 17pt, weight: "bold")[#title]
    #v(1.6em)
    #grid(
      columns: authors.len(),
      column-gutter: 2.2em,
      ..authors.map(a => align(center)[
        #text(size: 11pt)[#a.name] \
        #v(0.15em)
        #text(size: 9.5pt, style: "italic")[#a.affiliation] \
        #text(size: 9.5pt, font: "DejaVu Sans Mono")[#a.email]
      ])
    )
    #v(1.3em)
    #text(size: 10pt)[#datetime.today().display("[day padding:none] [month repr:long] [year]")]
  ]
  v(1.9em)

  // ---- abstract: LaTeX article style ----
  block(width: 100%, inset: (x: 0.42in))[
    #set par(justify: true, first-line-indent: 0em, leading: 0.55em)
    #align(center)[#text(size: 10pt, weight: "bold")[Abstract]]
    #v(0.5em)
    #text(size: 9.6pt)[#abstract]
    #if keywords != none [
      #v(0.9em)
      #text(size: 9.6pt)[#text(style: "italic")[Keywords:] #keywords]
    ]
  ]
  v(1.9em)

  body
}

#let tbl(caption: [], cols: (), header: (), ..rows) = figure(
  caption: caption,
  kind: table,
  table(
    columns: cols,
    stroke: none,
    table.hline(stroke: 0.7pt),
    table.header(..header.map(h => text(weight: "bold", size: 9pt)[#h])),
    table.hline(stroke: 0.4pt),
    ..rows.pos().map(c => text(size: 9pt)[#c]),
    table.hline(stroke: 0.7pt),
  ),
)
