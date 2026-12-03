# Shuin text rules (v0)

Normative definitions for tag parsing, title extraction and preview generation. Swift and TypeScript
implementations must agree with these rules and pass every case in `spec/fixtures/`.

> These rules are *Shuin's* definition, inspired by Bear's syntax. Where Bear's exact behaviour is
> unverified it is listed under [Open questions](#open-questions) rather than assumed.

## 1. Tags

A note's tags are derived from its body; they are never stored as separate truth.

### Scanning

1. Split the body into lines on `\n` or `\r\n`. Skip lines inside **fenced code blocks**; the fence lines
   themselves are skipped too. A fence **opens** on a line that, after leading whitespace, starts with
   three or more backticks or three or more tildes (a backtick fence's remaining text may not contain a
   backtick). It **closes** only on a line of the *same* character, at least as many of them, followed by
   nothing but whitespace. Any other line inside, including a fence of the other kind or a shorter
   one, is code. An unclosed fence runs to the end of the note.
2. Within remaining lines, blank out **inline code spans** (a backtick run plus the next run of the
   same length on the same line, with at least one character between them) before looking for tags.
3. Scan each line left to right for an **opening `#`**. A `#` opens a tag only if:
   - it is at the start of the line, or the previous character is whitespace; **and**
   - the next character exists and is neither whitespace nor `#`.
4. From an opening `#`, try in order:
   1. **Multi-word tag** — find the nearest following `#` on the same line such that the character
      before it is not whitespace and the character after it is end-of-line, whitespace, or
      punctuation (`.,;:!?)]}'"`). The tag text is everything between the two `#`s and must not
      itself contain `#`. It must contain at least one space (otherwise it is a plain tag, case 2).
   2. **Plain tag** — read until the next whitespace or `#`. Then strip trailing punctuation
      (`.,;:!?)]}'"` and `/`) repeatedly. Slashes directly after the remaining text are still
      consumed as part of the tag (not its path): `#a/` is tag `a` with the `/` drawn inside it and
      dropped from the preview, so typing toward `#a/b` stays one token.
5. Scanning resumes after the consumed text.

### Validity

A candidate is discarded (not a tag) if after the steps above:

- it is empty, or
- any `/`-separated segment is empty (`#a//b`, `#/a`), or
- it consists only of ASCII digits `0-9` (`#123` — treated as an issue/number reference).

### Output

- A tag **path** is the text without the leading `#` / closing `#`, e.g. `nested/tag`,
  `multi word tag`.
- Results are in order of first appearance, de-duplicated **case-insensitively**, keeping the first
  spelling seen.
- A tag implies its ancestors for navigation (`a/b/c` shows under `a` and `a/b`), but ancestors are
  **not** emitted unless they appear in the body on their own.

## 2. Title

1. Take the first line of the body that is not blank.
2. Strip a leading ATX heading marker (`#`–`######` followed by a space) and surrounding whitespace.
3. If nothing is left, the title is the empty string (UI shows "Untitled").

The title is the raw line text after step 2 — inline markdown (`**bold**`, tags) is **not** removed.

## 3. Preview

The preview is the note text *after* the title line, flattened for list rows.

1. Take all lines after the title line.
2. Skip blank lines, and lines inside fenced code blocks (fence markers included).
3. For each remaining line, trim leading whitespace, then strip in this order: heading marker
   (`#{1,6} `), blockquote marker (`> `), list marker (`- `, `* `, `+ `, `1. `), checkbox marker
   (`[ ] `, `[x] `, `[X] `), and finally tags (using the scanning rules in section 1). A list or
   checkbox marker that ends the (trimmed) line counts too, so an empty item (`-`, `- [ ]`)
   contributes nothing.
4. Remove inline emphasis markers (`**`, `__`, `*`, `_`, `~~`, `==`) and backticks; replace
   `[text](url)` with `text` (the url may contain one level of balanced parentheses). A backslash
   before ASCII punctuation is dropped and that character kept literally, never stripped as a marker.
5. Join the lines with a single space, collapse whitespace runs to one space, trim.
6. Truncate to **140 Unicode scalar values** (no ellipsis; the UI adds one if wanted).

## 4. Open todo

Drives the **Todo** smart view. A note has an open todo if any line outside fenced code blocks
(same fence rules as section 1) matches, after leading whitespace: a list marker (`-`, `*`, `+`, or
digits followed by `.`), at least one space or tab, then `[ ]`, then end-of-line or whitespace.
Checked boxes (`[x]`, `[X]`) never count.

## 5. Three-way merge

Used when a device has unsynced edits (`local`) to a note the server has since changed (`remote`);
`base` is the body both started from. The result is either a merged body or *conflict*. Conflict
means the caller keeps the server version and saves the local text as a separate "Conflicted copy".
Text is never silently dropped.

1. **Tokenize** each text. A token is one of: a newline (`\n`, `\r\n` or a lone `\r`, one token
   each), a maximal run of other whitespace, or a maximal run of non-whitespace. Concatenating the
   tokens reproduces the text exactly. ("Character" here means an extended grapheme cluster, which
   is why `\r\n` is a single newline.)
2. **Diff** `base` against `local` and against `remote` (token sequences). Each diff is a list of
   hunks: replace `base[oLo..<oHi]` with some new tokens (`oLo == oHi` for a pure insertion). Any
   minimal diff is acceptable; common prefix and suffix are trimmed first. If a diff needs more than
   1000 edits (or the inputs exceed 400,000 tokens), the result is *conflict*.
3. **Group** hunks. Walk both hunk lists in order of `oLo`. A group starts with the earliest unused
   hunk and absorbs every hunk from either side whose `oLo` is **<=** the group's current `oHi`, so
   overlapping *and touching* hunks end up together.
4. **Resolve** each group over the base range `[min oLo, max oHi)`:
   - only one side has hunks in the group: use that side's replacement;
   - both sides do: apply each side's hunks to that base range; if the two results are identical use
     it, otherwise the result is *conflict*.
5. Everything outside groups is copied from `base`. Tokens are concatenated.

Shortcuts: `local == remote` gives `local`; `local == base` gives `remote`; `remote == base` gives
`local`.

**Flags** (`pinned`, `archived`, `trashed`) merge one by one against their base, the value at the
synced revision: if the local value differs from the base, the local value wins, otherwise the remote
value does. Both sides changing a flag means both hold the same value, so flags never conflict. A
client that has no base for a flag keeps the local value. `trashed_at` follows `trashed`.
`spec/fixtures/flags.json` pins this.

Because step 2 may pick any minimal diff, implementations can differ on inputs where several
minimal diffs exist. `spec/fixtures/merge.json` only contains cases with one sensible answer.

## 6. Formatting commands

Editor commands are pure text edits: given the text and the selection (UTF-16 `[location, length]`),
a command yields *replace this range with this text, then select this range*, or nothing.
`spec/fixtures/format.json` pins them; the editor applies the edit through its ordinary
text-change path (so undo and sync see a normal edit).

**Inline: bold `**`, italic `*`, strikethrough `~~`, highlight `==`, code `` ` ``**

- Empty selection inside or touching a word: act on that word (letters, digits, `_`). Elsewhere:
  insert an empty pair with the caret between the markers.
- Already wrapped, by markers just outside the selection or at the selection's own ends: unwrap
  (toggle). Otherwise wrap.
- A selection is trimmed of leading and trailing spaces and tabs before wrapping.
- A selection across lines wraps each line separately, after any list, quote or heading marker
  (blank results are skipped). If every line is already wrapped, all are unwrapped instead. The
  result selects the whole affected lines.
- Bold and italic share `*` and nest. Bold counts as present with >= 2 stars each side; italic with
  an *odd* number (1 or 3). So `**x**` is bold only and italicising it gives `***x***`; removing
  bold from `***x***` leaves `*x*`.

**Link.** Selected text `t` becomes `[t](url)` with `url` selected. A selected URL becomes
`[](URL)` with the caret in the label. Nothing selected: `[](url)` with the caret in the label.
A selection inside an existing `[label](destination)` selects its destination instead (the text is
unchanged).

**Line commands** act on every line the selection touches; a selection that ends exactly at the
start of a line does not include that line. Line endings (`\n`, `\r\n`) are preserved; blank lines
are skipped when more than one line is selected.

- **Heading n (1-6):** replaces any existing `#`-marker with `n` hashes plus a space. Applying the
  level a block already has removes it. Level 0 removes the marker.
- **Bullet `- `, numbered `1. ` (renumbered from 1), todo `- [ ] `:** converts the line, keeping its
  indent. If every selected line already has that kind, the list syntax is removed instead.
  Converting to todo keeps a checked box checked (`1. [x] a` becomes `- [x] a`).
- **Quote `> `:** adds, or removes if every line is already quoted.
- **Indent / outdent:** two spaces per level; outdent removes up to two leading spaces (or one tab)
  and does nothing if there is nothing to remove.

With an empty selection the caret stays on its line, shifted by the length change of the line's
prefix. With a selection, the selection covers the changed lines (without their final newline).

## 7. Export file names

"Export all notes" writes one `.md` file per note that is not in Trash, holding its body as-is.
Given the notes' titles (section 2) in export order (oldest created first):

1. Start from the title; an empty title is `Untitled`.
2. Replace each `/ \ : * ? " < > |` and each control character (U+0000-U+001F, U+007F) with `-`.
3. Collapse whitespace runs to one space, then trim spaces and `.` from both ends.
4. Keep at most 80 Unicode scalar values, then trim again as in step 3. Empty now: `Untitled`.
5. Make names unique case-insensitively, in order: a name already used gets ` 2`, then ` 3`, and
   so on, skipping any number that would collide too.
6. Append `.md`.

`spec/fixtures/export.json` pins the list.

## 8. Renaming and deleting tags

Both are plain edits of note bodies; the tag list stays derived (section 1). `spec/fixtures/retag.json`
pins them.

**Tag names.** A name typed for a tag is normalised: split on `/`, collapse each segment's
whitespace runs to one space and trim it, rejoin with `/`. A name is **written** `#name` when it has
no space and `#name#` when it does. It is rejected if it contains `#` or a line break, a segment is
empty, or its written form does not scan (section 1) as exactly one tag with that path, which
rules out all-digit names and names ending in trailing punctuation such as `a.`.

**Which occurrences.** Renaming or deleting tag `p` acts on every tag occurrence found by section 1
scanning (so code is never touched) whose path, compared segment by segment and case-insensitively,
equals `p` or starts with `p`'s segments: a tag takes its subtags with it. Occurrences on a line are
handled right to left.

**Rename `p` to `q`.** The occurrence's new path is `q` plus the segments that followed `p` in it,
spelled as they were (`#P/x` renamed to `q` becomes `#q/x`). It is written as above, then:

- a plain occurrence keeps the slashes it consumed after its path (`#a/` becomes `#q/`), unless the
  result is multi-word;
- a multi-word occurrence that becomes plain keeps its closing `#` only when punctuation follows it
  (`#big idea#.` becomes `#q#.`, `#big idea# x` becomes `#q x`);
- a multi-word result followed by anything other than whitespace, end of line or punctuation gets
  a space after its closing `#` (`#a#b` with `a` renamed to `x y` becomes `#x y# #b`).

An invalid `q` changes nothing.

**Delete `p`.** Each occurrence is removed. If anything other than spaces or tabs precedes it on the
line, the spaces and tabs directly before it go too (`text #p more` becomes `text more`); otherwise
the spaces and tabs directly after it go (`#p #q` becomes `#q`). A line left blank is removed with its
line break, or with the line break before it when it is the last line.

## 9. Tag icons

Each icon in `ShuinCore`'s catalogue (`TagIcons`) has a stable id, a macOS SF Symbol, an Android
Material Symbol and lower-case English keywords; a keyword belongs to one icon only. A tag's default
icon comes from its last path segment, lower-cased:

1. Candidates are the whole segment, then its words (split on spaces, `-` and `_`) left to right.
2. The first candidate equal to a keyword, or equal to one after dropping a trailing `s`, picks the
   icon. No match: no icon, and the tag shows a plain `#`.

The user can choose another icon per tag. Choices are kept per device (not synced) keyed by the
lower-cased path; renaming a tag moves its choice and its subtags' with it, deleting drops them.
`spec/fixtures/tagicon.json` pins the defaults.

## Open questions

- Bear compatibility check for: numeric-only tags, tags directly after `(`/`>`, trailing
  punctuation, and multi-word tag termination. Verify against real Bear before v0.1.
- `#tag and C#` parses as the multi-word tag `tag and C` under rule 4.1. Probably want a word limit
  or to require the closing `#` to be followed by whitespace/EOL only.
- Preview emphasis stripping removes every `_` and `*`, so `snake_case` becomes `snakecase`. Needs
  word-boundary-aware stripping before v0.1.
- Case-insensitive de-duplication keeps the first spelling; decide whether the tag tree should
  merge `Work` / `work` in the UI.
