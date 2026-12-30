# `process-rules.ps1` Design Document

## 1. Purpose & Overview

[`process-rules.ps1`](../../src/static/process-rules.ps1) is a PowerShell 7.5+ script that reads a Norwegian housing company (*boligselskap* / *borettslag*) rule-set XML document and maintains permanent IDs (`pid`) and a per-`<dokument>` `<verifikasjon algoritme="sha256">` checksum manifest containing `<sjekksum pid-ref="..." hash="..." />` entries sorted by `pid-ref`.

Target elements inside each `<dokument>` are:

- `<p>` (*punktum* / plain-text sentence)
- `<pf>` (*formatert punktum* / formatted sentence)
- `<ledd-p>` (single-sentence subsection shorthand)
- `<punkt>` (plain-text list item)
- `<punkt-f>` (formatted list item)
- `<overskrift>` (headings for `<kapittel>` and `<paragraf>`; document-level `<tittel>` is excluded)

Hashes are stored exclusively in `<verifikasjon>` (never inline on individual clauses). The script also supports a read-only `-Verify` mode to detect edits, missing checksums, orphaned entries, or duplicate `pid`s.

It replaces the legacy C# `Processor` CLI in `src/processor/`.

---

## 2. Norwegian Domain Glossary & False Friends

| Term in Code / Files | English Meaning | Notes & False-Friend Warnings |
| --- | --- | --- |
| `regelsett` | Rule set | Root XML element (`<regelsett xmlns="urn:net.yxney.boligselskapsregler">`) |
| `vedtekter` | Bylaws / articles of association | Default input file [`src/static/vedtekter.xml`](../../src/static/vedtekter.xml) |
| `ordensregler` | House rules | [`src/static/ordensregler.xml`](../../src/static/ordensregler.xml) |
| `eksempel` | Example | Default output filename `vedtekter-eksempel-proc.xml` |
| `boligselskapsregler` | Housing company rules | Umbrella term (*boligselskap* covers *borettslag*, *boligaksjeselskap*, etc.); used in the XML namespace & [`boligselskapsregler.xsd`](../../src/static/boligselskapsregler.xsd) |
| `tittel` | Document title | Document-level title inside `<dokument>` (may contain `<linje>` child elements; no `pid`/`hash`) |
| `overskrift` | Heading | Heading for a `<kapittel>` or `<paragraf>` (supports `pid` and checksum in `<verifikasjon>`) |
| `kapittel` | Chapter | Top-level section inside `<dokument>` |
| `paragraf` | Section / article (`§`) | **False friend:** Not an English prose paragraph |
| `ledd` | Subsection / paragraph | Subdivision within a `<paragraf>` containing one or more `<p>`, `<pf>`, or `<punktliste>` children |
| `ledd-p` | Single-sentence subsection shorthand | Shorthand for `<ledd><p>…</p></ledd>` when a subsection has only one sentence/paragraph, avoiding extra nested XML |
| `p` (`punktum`) | Single grammatical sentence | **False friend:** Not an HTML paragraph (`<p>`) or general contract clause; in Norwegian legal drafting (*lovteknikk*), *punktum* is a single sentence within a provision (`typ_punktum` in XSD) |
| `pf` (`formatert punktum`) | Formatted sentence | Sentence with inline `<n>`, `<b>`, `<u>`, `<lov>` children |
| `punktliste` / `punkt` / `punkt-f` | List / list item / formatted list item | Bullet/numbered lists inside provisions |
| `verifikasjon` | Verification | Per-`<dokument>` manifest element holding `<sjekksum>` checksum entries |
| `sjekksum` | Checksum | Child element of `<verifikasjon>` binding a `pid-ref` to its SHA-256 `hash` |

---

## 3. Runtime Requirements & CLI Interface

Source: [`src/static/process-rules.ps1`](../../src/static/process-rules.ps1)

- **PowerShell version:** Requires **PowerShell 7.5+** (`#Requires -Version 7.5`, using .NET 9 APIs such as `[System.Convert]::ToHexStringLower(...)` and `[System.Security.Cryptography.SHA256]::HashData(...)`).
- **Strictness & error handling:** Runs with `Set-StrictMode -Version Latest` and `$ErrorActionPreference = 'Stop'`, and supports PowerShell common parameters via `[CmdletBinding()]` and comment-based `Get-Help`.

### Parameters

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `-Infile` | `string` | `$PSScriptRoot/vedtekter.xml` | Path to the input rule-set XML file. Resolved relative to the caller's working directory if provided, or the script directory by default. |
| `-Outfile` | `string` | `$PSScriptRoot/output/vedtekter-eksempel-proc.xml` | Path for the processed output XML file (ignored when `-Verify` is set). Missing parent directories are created automatically. |
| `-RegeneratePid` | `switch` | `$false` | Overwrites existing `pid` attributes on target elements with newly generated unique random IDs. By default, existing non-empty `pid`s are **preserved**. Cannot be combined with `-Verify`. |
| `-Verify` | `switch` | `$false` | Read-only mode: validates each `<dokument>` against its `<verifikasjon>` checksums without writing `-Outfile`. Exits with code `0` on success, or prints all issues and exits with code `1` on failure. |
| `-OmitXmlDeclaration` | `switch` | `$false` | Omits `<?xml version="1.0" encoding="utf-8"?>` and writes UTF-8 **without** a byte-order mark (BOM), matching the source XML files and XSLT stylesheets. |

---

## 4. Execution Flow

### 4.1 Path Resolution & Input Loading

1. **Parameter Check:** Throws `ArgumentException` if both `-Verify` and `-RegeneratePid` are specified.
2. **Path Resolution:**
   - Resolves `-Infile` via `(Resolve-Path -LiteralPath $Infile).ProviderPath` (throws if missing).
   - Resolves `-Outfile` via `$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Outfile)`.
3. **XML Reader Setup (`System.Xml.XmlReaderSettings`):**
   - `DtdProcessing = Ignore`: Skips `<!DOCTYPE ...>` declarations without error, unless the XML body references a DTD-defined entity (which throws `XmlException`).
   - `IgnoreWhitespace = $false`: Preserves insignificant whitespace and indentation from the input XML.
4. **DOM Loading:**
   - Loads the input into a `System.Xml.Linq.XDocument` and disposes the `XmlReader` in a `finally` block.
   - Standard XML 1.0 normalization applies on load (decoded character references such as `&#x2013;` → `–`, `\r\n` → `\n`, multiline attribute whitespace → spaces).
   - Throws `ArgumentException` if the document or its root element is `$null`.

### 4.2 Per-`<dokument>` Processing

Reads the root element's namespace (`$ns = $doc.Root.Name.Namespace`; `urn:net.yxney.boligselskapsregler` for `vedtekter.xml` and `ordensregler.xml`) and iterates over every `<dokument>` element independently.

Target elements inside each `<dokument>` (excluding anything inside `<verifikasjon>`) are elements whose `XName` is `$ns + 'p'`, `$ns + 'pf'`, `$ns + 'ledd-p'`, `$ns + 'punkt'`, `$ns + 'punkt-f'`, or `$ns + 'overskrift'`. There is **no temporal or version filtering**—all `<dokument>` versions and expired provisions are processed.

- **Text normalization & SHA-256 hashing:**
  - Extracts `$element.Value` (for `<pf>` and `<punkt-f>`, concatenating text of inline `<n>`, `<b>`, `<u>`, `<lov>` children without markup).
  - Replaces every run of Unicode whitespace (`\s+` in .NET default Unicode mode, including NBSP `\u00A0`) with a single ASCII space (`' '`). Leading and trailing whitespace is **not** trimmed.
  - Empty elements hash `""` (`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`); whitespace-only elements hash `" "` (`36a9e7f1c95b82ffb99743e0c5c4ce95d83c9a430aac59f84ef3cbfab6145068`).
  - Encodes as UTF-8, computes SHA-256 via `SHA256::HashData`, and formats as **64-character lowercase hex** via `Convert::ToHexStringLower`.

#### Generate / Update Mode (Default)

1. Scans `<dokument>` and all non-`<verifikasjon>` descendants to build a case-insensitive `HashSet` of used `pid`s (skipping target element `pid`s when `-RegeneratePid` is set). Throws `InvalidOperationException` on any duplicate `pid`.
2. For each target element:
   - Removes any legacy inline `hash` attribute.
   - Preserves an existing non-empty `pid` unless `-RegeneratePid` is set; otherwise generates a **12-character lowercase hex** `pid` from 6 cryptographically random bytes (`RandomNumberGenerator::Fill`), retrying on collision within the `<dokument>`.
   - Computes the SHA-256 hex digest and records `(pid, hash)`.
3. Removes any existing `<verifikasjon>` child and trims trailing pure-whitespace text nodes inside `<dokument>` so repeated runs are **idempotent**.
4. Appends `<verifikasjon algoritme="sha256">` containing `<sjekksum pid-ref="..." hash="..." />` entries **sorted alphabetically by `pid-ref`** (`StringComparer::Ordinal`), indented to match `<dokument>`.

#### Verify Mode (`-Verify`)

Performs a read-only check across every `<dokument>` and collects **all** issues before exiting:

- Duplicate `pid`s on `<dokument>` or any non-`<verifikasjon>` descendant.
- Missing or multiple `<verifikasjon>` elements (when target elements exist).
- Unsupported `algoritme` attribute (must be `sha256` if present).
- Missing `pid-ref`/`hash` or duplicate `pid-ref` entries inside `<verifikasjon>/<sjekksum>`.
- Target elements missing `pid` or missing from `<verifikasjon>`.
- SHA-256 hash mismatches between computed text digest and `<sjekksum/@hash>`.
- Orphaned `<sjekksum>` entries whose `pid` matches no target element.
- Stale inline `hash` attributes left on target elements.

Prints all errors and exits with code `1` if any issue is found; otherwise prints a summary and exits with code `0`.

### 4.3 Output Writing (Generate / Update Mode Only)

1. Creates the parent directory of `-Outfile` if it does not exist.
2. Configures `System.Xml.XmlWriterSettings`:
   - **Default (without `-OmitXmlDeclaration`):** Writes a 3-byte UTF-8 BOM (`EF BB BF`) and prepends `<?xml version="1.0" encoding="utf-8"?>` on line 1 before `<regelsett ...>`.
   - **With `-OmitXmlDeclaration`:** Sets `OmitXmlDeclaration = $true` and `UTF8Encoding($false)` (UTF-8 without BOM), matching source XML files.
   - DOM `\n` line endings are written as `Environment.NewLine`; comments and empty-element spacing (`<beskrivelse />`) are preserved.
3. Saves `$doc` to `-Outfile` and disposes the `XmlWriter` in a `finally` block.

---

## 5. Schema Alignment

In [`boligselskapsregler.xsd`](../../src/static/boligselskapsregler.xsd):

- **Reusable types:** `enm_hash_algoritme` (`sha256`), `typ_pid` (`xs:hexBinary`, 6 bytes / 12 hex digits), `typ_hash` (`xs:hexBinary`, 32 bytes / 64 hex digits), `typ_verifikasjon`, and `typ_sjekksum`.
- **`ag_permanent_id`:** Defines **only** optional `pid` (`r:typ_pid`); inline `hash` has been removed.
- **`typ_dokument`:** Allows an optional `<verifikasjon>` element (`minOccurs="0" maxOccurs="1"`) after the main body `<xs:choice>`.
- **Identity constraints on `<dokument>`:**
  - `unique_dokument_pid` (`<xs:unique>`): Guarantees every `@pid` across `<dokument>` and its rule descendants (including `.//r:overskrift`, excluding `<verifikasjon>`) is unique within that `<dokument>`, while still permitting unenriched source files without `@pid`.
  - `unique_verifikasjon_pid` (`<xs:unique>`): Guarantees each `<sjekksum/@pid-ref>` appears at most once in `<verifikasjon>`.
  - `keyref_verifikasjon_pid` (`<xs:keyref>`): Guarantees every `<sjekksum/@pid-ref>` in `<verifikasjon>` references an existing `@pid` within the same `<dokument>`.
