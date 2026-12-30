# `process-rules.ps1` Design Document

## 1. Purpose & Overview

[`process-rules.ps1`](../../src/static/process-rules.ps1) is a PowerShell 7.5+ script that reads a Norwegian housing company (*boligselskap* / *borettslag*) rule-set XML document, computes a SHA-256 content hash and generates (or preserves) a permanent ID (`pid`) for every `<p>` (*punktum* / sentence), `<pf>` (formatted sentence), `<ledd-p>` (single-sentence subsection shorthand), `<punkt>` (list item), and non-document `<tittel>` (heading/title for `<kapittel>` and `<paragraf>`) element, and writes the updated XML document to an output file.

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
| `tittel` | Title / heading | Heading for a `<dokument>` (which may contain `<linje>` child elements), `<kapittel>`, or `<paragraf>` |
| `kapittel` | Chapter | Top-level section inside `<dokument>` |
| `paragraf` | Section / article (`§`) | **False friend:** Not an English prose paragraph |
| `ledd` | Subsection / paragraph | Subdivision within a `<paragraf>` containing one or more `<p>`, `<pf>`, or `<punktliste>` children |
| `ledd-p` | Single-sentence subsection shorthand | Shorthand for `<ledd><p>…</p></ledd>` when a subsection has only one sentence/paragraph, avoiding extra nested XML |
| `p` (`punktum`) | Single grammatical sentence | **False friend:** Not an HTML paragraph (`<p>`) or general contract clause; in Norwegian legal drafting (*lovteknikk*), *punktum* is a single sentence within a provision (`typ_punktum` in XSD) |
| `pf` (`formatert punktum`) | Formatted sentence | Sentence with inline `<n>`, `<b>`, `<u>`, `<lov>` children |
| `punktliste` / `punkt` / `punkt-f` | List / list item / formatted list item | Bullet/numbered lists inside provisions |

---

## 3. Runtime Requirements & CLI Interface

Source: [`src/static/process-rules.ps1`](../../src/static/process-rules.ps1)

- **PowerShell version:** Requires **PowerShell 7.5+** (`#Requires -Version 7.5`, using .NET 9 APIs such as `[System.Convert]::ToHexStringLower(...)` and `[System.Security.Cryptography.SHA256]::HashData(...)`).
- **Strictness & error handling:** Runs with `Set-StrictMode -Version Latest` and `$ErrorActionPreference = 'Stop'`, and supports PowerShell common parameters via `[CmdletBinding()]` and comment-based `Get-Help`.

### Parameters

| Parameter | Type | Default | Description |
| --- | --- | --- | --- |
| `-Infile` | `string` | `$PSScriptRoot/vedtekter.xml` | Path to the input rule-set XML file. Resolved relative to the caller's working directory if provided, or the script directory by default. |
| `-Outfile` | `string` | `$PSScriptRoot/output/vedtekter-eksempel-proc.xml` | Path for the processed output XML file. Missing parent directories are created automatically. |
| `-PreserveExistingPid` | `switch` | `$false` | Preserves any existing non-empty `pid` attribute on `<p>`, `<pf>`, `<ledd-p>`, `<punkt>`, and non-document `<tittel>` elements instead of overwriting it with a newly generated random ID. `hash` is always recomputed. |
| `-OmitXmlDeclaration` | `switch` | `$false` | Omits `<?xml version="1.0" encoding="utf-8"?>` and writes UTF-8 **without** a byte-order mark (BOM), matching the source XML files and XSLT stylesheets. |

---

## 4. Execution Flow

### 4.1 Path Resolution & Input Loading

1. **Path Resolution:**
   - Resolves `-Infile` to an existing filesystem path via `(Resolve-Path -LiteralPath $Infile).ProviderPath` (throws if the input file does not exist).
   - Resolves `-Outfile` via `$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Outfile)` so relative paths work reliably even before the output file or parent directory exists.
2. **XML Reader Setup (`System.Xml.XmlReaderSettings`):**
   - `DtdProcessing = Ignore`: Skips `<!DOCTYPE ...>` declarations without error, unless the XML body references a DTD-defined entity (which throws `XmlException`).
   - `IgnoreWhitespace = $false`: Preserves insignificant whitespace and indentation from the input XML.
3. **DOM Loading:**
   - Loads the input file into a `System.Xml.Linq.XDocument` (disposing the `XmlReader` in a `finally` block).
   - Standard XML 1.0 normalization applies on load:
     - Character references (e.g., `&#x2013;`) are decoded to literal UTF-8 characters (`–`).
     - Input `\r\n` line endings are normalized to `\n` in the DOM.
     - Multiline attribute values (e.g., `erstatter`) are normalized to spaces.
   - Throws `ArgumentException` if the loaded document or its root element is `$null`.

### 4.2 Element Selection & Processing

1. **Namespace Resolution:**
   - Reads the root element's XML namespace (`$ns = $doc.Root.Name.Namespace`; for `vedtekter.xml` and `ordensregler.xml`, `urn:net.yxney.boligselskapsregler`). If the root has no namespace, `$ns` is `XNamespace.None`.
2. **Element Query:**
   - Iterates over `$doc.Root.Descendants()` in document order, matching elements whose `XName` is `$ns + 'p'`, `$ns + 'pf'`, `$ns + 'ledd-p'`, `$ns + 'punkt'`, or `$ns + 'tittel'`.
   - Document-level `<dokument>/<tittel>` elements are explicitly excluded and left untouched.
   - For `<pf>` elements, `$element.Value` concatenates the text content of inline child elements (`<n>`, `<b>`, `<u>`, `<lov>`) while ignoring markup tags and attributes.
   - **No temporal or version filtering:** Processes `<p>`, `<pf>`, `<ledd-p>`, `<punkt>`, and non-document `<tittel>` across all `<dokument>` versions (e.g., historical `v1` and current `v2`) and expired elements (`gyldig-til="..."`).
   - **Element-name specificity:** Only `<p>`, `<pf>`, `<ledd-p>`, `<punkt>`, and `<kapittel>`/`<paragraf>` `<tittel>` elements are processed; other sentence/list elements (`<paragraf-p>`, `<punkt-f>`) and document-level `<dokument>/<tittel>` are untouched.
3. **Per-Element Mutation (in-place on `$doc`):**
   - **Whitespace normalization:** Extracts `$element.Value` and replaces every run of one or more **Unicode** whitespace characters (`\s+` in .NET default Unicode mode, matching `[\f\n\r\t\v\x85\p{Z}]` including NBSP `\u00A0`) with a single ASCII space (`' '`).
     - Leading and trailing whitespace inside the element is **not** trimmed—if present, it collapses to a single leading/trailing `' '`.
     - Empty `<p/>` hashes `""` (`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`), whereas `<p> </p>` hashes `" "` (`36a9e7f1c95b82ffb99743e0c5c4ce95d83c9a430aac59f84ef3cbfab6145068`).
   - **Content hash (`hash` attribute):**
     1. Encodes the normalized text as UTF-8 bytes.
     2. Computes the **SHA-256** digest (32 bytes) via `[System.Security.Cryptography.SHA256]::HashData($textBytes)`.
     3. Formats the digest as **64-character lowercase hexadecimal** (`[System.Convert]::ToHexStringLower($hashBytes)`), matching the `hash` attribute in `ag_permanent_id` (`xs:hexBinary`, `<xs:length value="32" />`) in [`boligselskapsregler.xsd`](../../src/static/boligselskapsregler.xsd).
     4. Sets (creates or overwrites) an unqualified `hash` attribute on the element.
   - **Permanent ID (`pid` attribute):**
     1. Checks `$element.Attribute('pid')`. If `-PreserveExistingPid` is set and `pid` already has a non-empty value, leaves `pid` unchanged.
     2. Otherwise fills 6 bytes via `[System.Security.Cryptography.RandomNumberGenerator]::Fill($randomBytes)`, formats them as **12-character lowercase hexadecimal** (`[System.Convert]::ToHexStringLower($randomBytes)`, matching `pid` in `ag_permanent_id`: `xs:hexBinary`, `<xs:length value="6" />`), and sets an unqualified `pid` attribute on the element.
   - **Attribute ordering:** When added to an element that did not already have them, `hash` and `pid` are appended after existing attributes in `hash="..." pid="..."` order.

### 4.3 Output Writing

1. Creates the parent directory of `-Outfile` if it does not exist.
2. Configures `System.Xml.XmlWriterSettings`:
   - **Default (without `-OmitXmlDeclaration`):** Uses default `XmlWriterSettings`, which writes a **3-byte UTF-8 BOM (`EF BB BF`)** and prepends `<?xml version="1.0" encoding="utf-8"?>` on line 1 directly before `<regelsett ...>` with no newline.
   - **With `-OmitXmlDeclaration`:** Sets `OmitXmlDeclaration = $true` and `UTF8Encoding($false)` (UTF-8 **without** BOM), preserving the BOM-less, declaration-less format of `vedtekter.xml` / `ordensregler.xml`.
   - In both modes, DOM `\n` line endings are written as `Environment.NewLine` (`\r\n` on Windows, `\n` on Linux/macOS), and comments (`<!-- ... -->`) and empty-element spacing (`<beskrivelse />`) are preserved.
3. Saves `$doc` to `-Outfile` and disposes the `XmlWriter` in a `finally` block.

---

## 5. Schema Alignment & Notes

- **XSD alignment:** [`boligselskapsregler.xsd`](../../src/static/boligselskapsregler.xsd) defines both `pid` (`xs:hexBinary`, length `6` bytes) and `hash` (`xs:hexBinary`, length `32` bytes) in `ag_permanent_id`, which is included on `<p>`, `<ledd-p>`, and `<punkt>` (`typ_punktum` → `typ_setning` → `ag_id_optional`), on `<pf>` (`typ_punktum_f` → `typ_formatert_setning` → `ag_id_optional`), and on `<kapittel><tittel>` and `<paragraf><tittel>` (`typ_tittel`). Document-level `<dokument><tittel>` does not include `ag_permanent_id`. The script does not perform XSD validation itself, but its 12-hex-char `pid` and 64-hex-char SHA-256 `hash` values conform to those schema types.
