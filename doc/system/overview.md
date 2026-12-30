# Rule Document System Overview

## 1. Purpose & Core Idea

This repository manages Badebakken borettslag's formal rule documents—bylaws ([`vedtekter.xml`](../../src/static/vedtekter.xml)) and house rules ([`ordensregler.xml`](../../src/static/ordensregler.xml))—as **single temporal XML master files** validated by [`boligselskapsregler.xsd`](../../src/static/boligselskapsregler.xsd).

Instead of keeping separate copies of the bylaws for every general assembly (*generalforsamling*) amendment since 1987, all historical and current provisions live together in one XML tree:

- **`<versjoner>`** lists each major document edition (`<versjon>`), with `nummer`, `dokument-ref` (referencing `<dokument>`), optional `erstatter` (replaced version/document ID), and optional `gyldig-til`. Each `<versjon>` contains a **`<revisjoner>`** element listing its revisions (`<revisjon>`), starting at **`nummer="0"`** as the baseline (single source of truth for the initial `vedtaksdato`, `gyldig-fra`, and `<vedtak>`), followed by numbered amendments (`nummer="1"`, `2`, …) with their `gyldig-fra`, `<vedtak>`, optional `<beskrivelse>`, and `<endringer>`. When transforming into destination documents, revision `0` can be handled specially (e.g., omitting revision metadata).
- **`<dokumenter>`** contains the structural hierarchy (`<dokument>` → `<kapittel>` → `<paragraf>` → `<ledd>` / `<ledd-p>` → `<p>` / `<pf>` / `<punktliste>`), where `<ledd-p>` is a shorthand for `<ledd><p>…</p></ledd>` on subsections with only one sentence/paragraph to avoid writing verbose nested XML. Document-level lifecycle dates and `erstatter` live on `<versjon>` / `<revisjon>` rather than `<dokument>`; individual rule nodes inside `<dokument>` carry sparse `gyldig-fra`, `gyldig-til`, and `erstatter` attributes at whichever level an addition, replacement, or deletion occurred.

From a single temporal master file, a multi-stage processing pipeline produces:

1. Stable permanent element identifiers (`pid`) and a per-document `<verifikasjon>` SHA-256 checksum manifest for change tracking and integrity verification.
2. Standalone, point-in-time XML snapshots for each `<revisjon>` date.
3. Formatted outputs (such as HTML) with accurate automatic legal numbering (`§`, subsections, and numbered lists) for any historical or current revision.

### Rule-Set Types (`<regelsett type="...">`)

- **`vedtekter`** — Bylaws, adopted by *generalforsamlingen* with a 2/3 majority vote. See [`vedtekter.md`](../regler/vedtekter.md) for legal background and the 2005 transition.
- **`husordensregler`** — House rules, set by *styret* (or *generalforsamlingen*).
- **`retningslinjer`** — Guidelines that should be referenced in and are formally connected to `vedtekter`, and therefore also require a 2/3 majority vote at *generalforsamlingen*.

---

## 2. Intended Processing Pipeline

```mermaid
flowchart LR
    A["Master XML (vedtekter.xml / ordensregler.xml)"] --> B["ID & Hash Enrichment (process-rules.ps1)"]
    B --> C["Stage 1: Date Inheritance (preprocess1.xslt)"]
    C --> D["Stage 2: Per-Revision Split & Filter (preprocess.xslt)"]
    D --> E["Snapshot XML per Revision (vedtekter-YYYY-MM-DD.xml)"]
    E --> F["Presentation Rendering (html/vedtekter.xslt)"]
    F --> G["HTML Output (vedtekter-YYYY-MM-DD.html)"]
```

### Why Filter XML *Before* Rendering HTML?

[`html/vedtekter.xslt`](../../src/static/html/vedtekter.xslt) uses XSLT's `<xsl:number>` instruction to automatically number chapters, `§` sections (`<paragraf>`), subsections (`<ledd>`), and list items (`<punkt>`).

In XSLT, `<xsl:number>` counts nodes **in the input XML tree**. If expired (`gyldig-til`) or not-yet-effective (`gyldig-fra`) provisions are still present in the tree during HTML rendering, `<xsl:number>` counts those inactive siblings too and produces incorrect legal numbering.

Materializing a pre-filtered XML snapshot for each `<revisjon>` date solves two problems at once:

1. **Accurate numbering:** Presentation stylesheets (`html/vedtekter.xslt`, future PDF/Markdown stylesheets) stay completely date-unaware and `<xsl:number>` works out of the box.
2. **Diffable snapshots:** Each revision's effective rule set exists as a clean standalone XML file (`vedtekter-YYYY-MM-DD.xml`) whose elements carry stable `pid` attributes.

---

## 3. Pipeline Stages & Components

### 3.1 Tooling Bootstrap — [`get-tools.ps1`](../../src/static/get-tools.ps1) & [`transform.ps1`](../../src/static/transform.ps1)

- [`get-tools.ps1`](../../src/static/get-tools.ps1) downloads Saxon-HE 12.10 (`saxon-he-12.10.jar` and its companion `lib/` JARs) into `src/lib/` using `src/temp/` as an extraction directory.
- [`transform.ps1`](../../src/static/transform.ps1) ensures Saxon-HE is present via `get-tools.ps1` and invokes `java -jar <saxon> -s:<Infile> -xsl:<Template> [-o:<Outfile>] [<ParameterString>]`.

### 3.2 Permanent IDs & Verification Checksums — [`process-rules.ps1`](../../src/static/process-rules.ps1)

Preserves (or generates) 12-character lowercase hex permanent IDs (`pid`) on `<p>`, `<pf>`, `<ledd-p>`, `<punkt>`, `<punkt-f>`, and `<overskrift>` elements, and writes a sorted `<verifikasjon algoritme="sha256">` block of `<sjekksum pid-ref="..." hash="..." />` SHA-256 entries at the end of each `<dokument>` (with a read-only `-Verify` mode). See [`process-rules.md`](process-rules.md) for full details.

### 3.3 Preprocess Stage 1: Date Inheritance — [`preprocess1.xslt`](../../src/static/preprocess1.xslt)

- **Design goal:** Propagate `gyldig-fra` (default `1900-01-01`) and `gyldig-til` (default `9999-12-31`) top-down from parent elements (`<dokument>`, `<kapittel>`, `<paragraf>`, `<ledd>`, etc.) to all descendant rule elements. The effective date interval `[gyldig-fra, gyldig-til]` is **inclusive** on both endpoints (*fra og med* / *til og med*).
- **Why:** In the master XML, validity dates are only written where an amendment occurred—child `<ledd>` and `<p>` elements inherit their parent's dates implicitly. Explicitly writing `gyldig-fra` and `gyldig-til` onto every rule node normalizes the tree so Stage 2 can filter any node locally without traversing `ancestor::*` axes.

### 3.4 Preprocess Stage 2: Per-Revision Snapshot Splitting — [`preprocess.xslt`](../../src/static/preprocess.xslt)

- **Design goal:** Match every `/r:regelsett/r:versjoner/r:versjon/r:revisjoner/r:revisjon`, read `$versjon` (`../../@nummer`), `$revisjonNummer` (`@nummer`), `$revisjon` (`@gyldig-fra`), and `$dokumentId` (`../../@dokument-ref`), and emit one standalone XML document per revision (`{$outdirectory}/{$outfilename}-{$revisjon}.xml`) via XSLT 2.0 `<xsl:result-document>`.
- Within `mode="file"`, each output snapshot is intended to retain only:
  - The `<dokument>` whose `@id` matches `$dokumentId` (e.g., `v1` vs. `v2`), and
  - Descendant provisions whose effective date interval covers `$revisjon`.

### 3.5 HTML Rendering & Orchestration — [`transform_html.ps1`](../../src/static/transform_html.ps1) & [`html/vedtekter.xslt`](../../src/static/html/vedtekter.xslt)

- [`transform_html.ps1`](../../src/static/transform_html.ps1) orchestrates running the preprocessing step into `src/static/output/<name>-xml/` and (currently commented out) running the HTML transformation.
- [`html/vedtekter.xslt`](../../src/static/html/vedtekter.xslt) renders `<dokument>`, `<kapittel>`, `<paragraf>`, and `<p>` elements into HTML headings and paragraphs with `<xsl:number>`.

---

## 4. Current Implementation Status & Open Work

The preprocessing and HTML pipeline in `src/static/` is a work in progress with a few unfinished pieces to keep in mind when resuming work:

1. **`preprocess1.xslt` XSLT parameter inheritance:**
   - Currently uses `<xsl:param name="gyldig-fra" select="if (@gyldig-fra) then @gyldig-fra else '1900-01-01'"/>`. In XSLT, `<xsl:param select="..."/>` is only evaluated when the caller did *not* pass `<xsl:with-param>`. Once `<dokument>` passes `gyldig-fra` to its children, child overrides (such as `<paragraf gyldig-fra="2009-05-07">`) will not override `$gyldig-fra` for their own descendants unless computed in an `<xsl:variable>` (e.g., `select="(@gyldig-fra, $gyldig-fra)[1]"`) and written after copying `@* except (@gyldig-fra, @gyldig-til)`.
   - Using `tunnel="yes"` on `<xsl:param>` and `<xsl:with-param>` is also recommended so date parameters automatically pass through unmatched wrapper elements (`<regelsett>`, `<dokumenter>`).
2. **`preprocess.xslt` filtering in `mode="file"`:**
   - `<xsl:result-document>` per `<revisjon>` is in place, but `mode="file"` is currently an identity copy; the templates that prune non-matching `<dokument>` IDs and out-of-range `[gyldig-fra, gyldig-til]` elements still need to be added (using `tunnel="yes"` parameters for `$revisjon` and `$dokumentId`).
3. **Parameter names in `transform_html.ps1`:**
   - [`transform_html.ps1`](../../src/static/transform_html.ps1) currently passes `output.filename` and `output.directory`, whereas [`preprocess.xslt`](../../src/static/preprocess.xslt) declares `<xsl:param name="outfilename"/>` and `<xsl:param name="outdirectory"/>`, and Stage 1 (`preprocess1.xslt`) is not yet chained before `preprocess.xslt`.
4. **Target input of `vedtekter.xslt`:**
   - [`html/vedtekter.xslt`](../../src/static/html/vedtekter.xslt) still contains an outer `<xsl:template match="r:revisjon">` (now invoked via `r:versjoner/r:versjon/r:revisjoner/r:revisjon` and reading `../../@dokument-ref`) with `<xsl:result-document href="../output/html/vedtekter-{@ikrafttredelse}.html">` (referencing an older `@ikrafttredelse` attribute name) from before the snapshot-splitting logic was factored out into `preprocess.xslt`, and only covers a subset of rule elements (`<p>`, not yet `<ledd>`, `<pf>`, `<punktliste>`, etc.).
5. **Revisit out-of-sync historical metadata comments:**
   - XML comments prefixed with `OBS/OUT-OF-SYNC:` in [`vedtekter.xml`](../../src/static/vedtekter.xml) and [`ordensregler.xml`](../../src/static/ordensregler.xml) mark date discrepancies and mismatched `<endring regel-ref="...">` values discovered during migration to the `<versjon>`/`<revisjon>` hierarchy.
