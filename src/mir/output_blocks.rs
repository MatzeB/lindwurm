//! Expected output interleaved with the functions of a `.mi` test (Python's
//! `mir/output_blocks.py`).
//!
//! Running a test's RUN line prints a MIR file: a preamble (target declarations and dialect
//! imports), the functions, and possibly lines after the last one. The test file keeps each part
//! next to what it belongs to, as fenced blocks of comment lines:
//!
//! ```text
//! // RUN: --run-pass=...
//! target triple = "..."
//! func @abs {
//!   ...
//! }
//! // ```output
//! // func @abs {
//! //   ...
//! // }
//! // ```
//! ```
//!
//! Each `output` block follows its function. The preamble and postamble repeat little more than
//! the input's header, so a test tracks them only on request: the `preamble` block follows the
//! input's own declarations and imports, the `postamble` block, for whatever the output prints
//! after its last function, follows the last function's block. Only blank lines may come in
//! between. Block lines are the output lines prefixed with `// `, or `//` alone for an empty
//! line. Function boundaries come from the MIR scanner, so braces, `//` and fences in strings or
//! comments cannot move them. Files use `\n` line endings.
use crate::bformat;
use crate::bytes::{ByteStrExt, ByteString, join};
use crate::mir_parse::scan::{Kind, scan};

pub const PREAMBLE: &str = "preamble";
pub const OUTPUT: &str = "output";
pub const POSTAMBLE: &str = "postamble";
const CLOSE_FENCE: &str = "// ```";

/// A test file or an output that the block format cannot represent.
#[derive(Debug, PartialEq, Eq)]
pub struct OutputBlockError(pub String);
impl std::fmt::Display for OutputBlockError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.write_str(&self.0)
    }
}
impl std::error::Error for OutputBlockError {}
type Result<T> = std::result::Result<T, OutputBlockError>;
fn fail<T>(message: impl Into<String>) -> Result<T> {
    Err(OutputBlockError(message.into()))
}

/// Zero-based indexes of a function's `func` line and closing-brace line.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct FunctionSpan {
    pub name: ByteString,
    pub first: usize,
    pub last: usize,
}

/// The functions of a MIR file, and the last line of its header (the line of the last
/// declaration or import before the first function, `None` if there is none).
#[derive(Debug)]
pub struct FileSpans {
    pub header_last: Option<usize>,
    pub functions: Vec<FunctionSpan>,
}

/// Zero-based indexes of the fence lines, and the unprefixed lines between.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct OutputBlock {
    pub kind: &'static str,
    pub first: usize,
    pub last: usize,
    pub lines: Vec<ByteString>,
}

#[derive(Clone, Debug)]
pub struct TestFunction {
    pub span: FunctionSpan,
    pub block: Option<OutputBlock>,
}

/// A test file's lines, its functions and blocks, and blocks out of place.
#[derive(Debug)]
pub struct TestFile {
    pub lines: Vec<ByteString>,
    pub header_last: Option<usize>,
    pub preamble: Option<OutputBlock>,
    pub functions: Vec<TestFunction>,
    pub postamble: Option<OutputBlock>,
    pub orphans: Vec<OutputBlock>,
}

/// A printed MIR file in the parts its blocks hold.
#[derive(Clone, Debug, Default)]
pub struct Output {
    pub preamble: Vec<ByteString>,
    pub functions: Vec<(ByteString, Vec<ByteString>)>,
    pub postamble: Vec<ByteString>,
}
impl Output {
    fn function(&self, name: &[u8]) -> Option<&Vec<ByteString>> {
        self.functions
            .iter()
            .find(|(n, _)| n.as_bytes() == name)
            .map(|(_, l)| l)
    }
}

fn lines_of(text: &[u8]) -> Result<Vec<ByteString>> {
    if text.contains(&b'\r') {
        return fail("carriage returns are not supported; use \\n");
    }
    Ok(text.split(|&b| b == b'\n').map(ByteString::from).collect())
}

/// The header end and every top-level function of `text`, in order.
pub fn scan_spans(text: &[u8]) -> Result<FileSpans> {
    let mut tokens = scan(text);
    let mut spans: Vec<FunctionSpan> = Vec::new();
    let mut header_last = None;
    let mut previous_newline = true;
    let mut depth = 0usize;
    let mut name: Option<ByteString> = None;
    let mut first = 0;
    let mut i = 0;
    let word_is = |tokens: &[crate::mir_parse::scan::Token], i: usize, w: &str| matches!(&tokens[i].kind, Kind::Word(t) if t == w);
    while i < tokens.len() {
        let token = tokens[i].clone();
        let line = token.line - 1;
        if let Kind::Error(message) = &token.kind {
            return fail(message.clone());
        }
        if token.kind == Kind::End {
            break;
        }
        if depth == 0
            && name.is_none()
            && previous_newline
            && word_is(&tokens, i, "data")
            && tokens
                .get(i + 1)
                .is_some_and(|t| t.kind == Kind::Punct('{'))
        {
            // The module's data, in LLVM syntax up to a `}` alone on a line.
            let open = tokens[i + 1].clone();
            let rest = &text[open.start + 1..];
            let Some(eol) = rest
                .iter()
                .position(|&b| b == b'\n')
                .filter(|&n| rest[..n].trim_text().is_empty())
            else {
                return fail(format!(
                    "line {}: expected the end of the line after '{{'",
                    open.line
                ));
            };
            let mut offset = open.start + 1 + eol + 1;
            let mut data_line = open.line + 1;
            loop {
                if offset >= text.len() {
                    return fail(format!("line {}: missing '}}' alone on a line", open.line));
                }
                let end = text[offset..]
                    .iter()
                    .position(|&b| b == b'\n')
                    .map_or(text.len(), |n| offset + n);
                if text[offset..end].trim_text() == b"}" {
                    let mut rest_tokens =
                        crate::mir_parse::scan::scan_from(text, end.min(text.len()), data_line, 1);
                    tokens.truncate(i + 2);
                    tokens.append(&mut rest_tokens);
                    break;
                }
                offset = end + 1;
                data_line += 1;
            }
            // Continue with the token after the block.
            i += 2;
            let after = tokens[i].clone();
            if let Kind::Error(message) = &after.kind {
                return fail(message.clone());
            }
            if spans.is_empty() {
                header_last = Some(after.line - 1);
            }
            if after.kind == Kind::End {
                break;
            }
            previous_newline = after.kind == Kind::Newline;
            i += 1;
            continue;
        } else if depth == 0 && word_is(&tokens, i, "func") {
            if let Some(n) = &name {
                return fail(format!(
                    "line {}: expected '{{' after @{}",
                    line + 1,
                    n.escaped()
                ));
            }
            if !previous_newline {
                return fail(format!("line {}: 'func' must start its line", line + 1));
            }
            if tokens.get(i + 1).map(|t| &t.kind) != Some(&Kind::Punct('@')) {
                return fail(format!("line {}: expected '@' after 'func'", line + 1));
            }
            let symbol: ByteString = match tokens.get(i + 2).map(|t| &t.kind) {
                Some(Kind::Word(t)) => t.as_str().into(),
                Some(Kind::Quoted(t)) => t.clone(),
                _ => return fail(format!("line {}: expected a function name", line + 1)),
            };
            if spans.iter().any(|s| s.name == symbol) {
                return fail(format!(
                    "line {}: function @{} is defined twice",
                    line + 1,
                    symbol.escaped()
                ));
            }
            name = Some(symbol);
            first = line;
            i += 3;
            previous_newline = false;
            continue;
        } else if token.kind == Kind::Punct('{') {
            if name.is_none() {
                return fail(format!("line {}: '{{' outside a function", line + 1));
            }
            depth += 1;
        } else if token.kind == Kind::Punct('}') {
            if depth == 0 {
                return fail(format!("line {}: unmatched '}}'", line + 1));
            }
            depth -= 1;
            if depth == 0 {
                let function = name.take().expect("inside a function");
                match tokens.get(i + 1).map(|t| &t.kind) {
                    Some(Kind::Newline | Kind::End) => {}
                    Some(Kind::Error(message)) => return fail(message.clone()),
                    _ => {
                        return fail(format!(
                            "line {}: the closing '}}' of @{} must end its line",
                            line + 1,
                            function.escaped()
                        ));
                    }
                }
                spans.push(FunctionSpan {
                    name: function,
                    first,
                    last: line,
                });
                // The newline after the brace.
                i += 1;
                previous_newline = false;
                continue;
            }
        } else if spans.is_empty() && name.is_none() && token.kind != Kind::Newline {
            header_last = Some(line);
        }
        previous_newline = token.kind == Kind::Newline;
        i += 1;
    }
    if let Some(n) = name {
        return fail(format!(
            "line {}: function @{} is not closed",
            first + 1,
            n.escaped()
        ));
    }
    Ok(FileSpans {
        header_last,
        functions: spans,
    })
}

fn read_block(lines: &[ByteString], kind: &'static str, first: usize) -> Result<OutputBlock> {
    let mut contents = Vec::new();
    for (index, line) in lines.iter().enumerate().skip(first + 1) {
        if line.as_bytes() == CLOSE_FENCE.as_bytes() {
            return Ok(OutputBlock {
                kind,
                first,
                last: index,
                lines: contents,
            });
        }
        if line.as_bytes() == b"//" {
            contents.push(ByteString::new());
        } else if let Some(text) = line.strip_prefix("// ") {
            contents.push(text.into());
        } else {
            return fail(format!(
                "line {}: {kind} block opened on line {} is not closed; its lines start with '// ' up to '{CLOSE_FENCE}'",
                index + 1,
                first + 1
            ));
        }
    }
    fail(format!("line {}: {kind} block is not closed", first + 1))
}

/// The `kind` block that follows line `after`, past blank lines only.
fn attached(
    lines: &[ByteString],
    blocks: &mut Vec<OutputBlock>,
    after: Option<usize>,
    kind: &str,
) -> Option<OutputBlock> {
    let mut index = after.map_or(0, |a| a + 1);
    while index < lines.len() && lines[index].trim_text().is_empty() {
        index += 1;
    }
    let position = blocks
        .iter()
        .position(|b| b.first == index && b.kind == kind)?;
    Some(blocks.remove(position))
}

fn open_fence(line: &[u8]) -> Option<&'static str> {
    match line {
        b"// ```preamble" => Some(PREAMBLE),
        b"// ```output" => Some(OUTPUT),
        b"// ```postamble" => Some(POSTAMBLE),
        _ => None,
    }
}

/// Functions, their blocks, and the blocks that are out of place.
pub fn read_test_file(text: &[u8]) -> Result<TestFile> {
    let lines = lines_of(text)?;
    let spans = scan_spans(text)?;
    let mut inside = vec![false; lines.len()];
    for span in &spans.functions {
        for flag in &mut inside[span.first..=span.last] {
            *flag = true;
        }
    }
    let mut blocks: Vec<OutputBlock> = Vec::new();
    let mut index = 0;
    while index < lines.len() {
        if let Some(kind) = open_fence(&lines[index])
            && !inside[index]
        {
            let block = read_block(&lines, kind, index)?;
            index = block.last;
            blocks.push(block);
        }
        index += 1;
    }
    let preamble = attached(&lines, &mut blocks, spans.header_last, PREAMBLE);
    let mut functions = Vec::new();
    for span in spans.functions {
        let block = attached(&lines, &mut blocks, Some(span.last), OUTPUT);
        functions.push(TestFunction { span, block });
    }
    let postamble = functions.last().and_then(|last| {
        let end = last.block.as_ref().map_or(last.span.last, |b| b.last);
        attached(&lines, &mut blocks, Some(end), POSTAMBLE)
    });
    Ok(TestFile {
        lines,
        header_last: spans.header_last,
        preamble,
        functions,
        postamble,
        orphans: blocks,
    })
}

/// The printed output in the parts the blocks of a test hold.
pub fn split_output(text: &[u8]) -> Result<Output> {
    if !text.is_empty() && !text.ends_with(b"\n") {
        return fail("output does not end with a newline");
    }
    let mut lines = lines_of(text)?;
    lines.pop();
    if lines.iter().any(|l| l.as_bytes() == b"```") {
        return fail("an output line '```' would close its block");
    }
    let spans = scan_spans(text)?.functions;
    let Some(first) = spans.first() else {
        return Ok(Output {
            preamble: lines,
            ..Output::default()
        });
    };
    let mut result = Output {
        preamble: lines[..first.first].to_vec(),
        ..Output::default()
    };
    for (position, span) in spans.iter().enumerate() {
        let stop = spans.get(position + 1).map_or(span.last + 1, |s| s.first);
        result
            .functions
            .push((span.name.clone(), lines[span.first..stop].to_vec()));
    }
    result.postamble = lines[spans.last().unwrap().last + 1..].to_vec();
    Ok(result)
}

/// The printed output in parts at `marks`, where the driver noted that the output of a function,
/// or with `None` the module's, starts: for assembly, which does not scan as MIR.
pub fn split_marked_output(text: &[u8], marks: &[(Option<ByteString>, usize)]) -> Result<Output> {
    if !text.is_empty() && !text.ends_with(b"\n") {
        return fail("output does not end with a newline");
    }
    if text.split(|&b| b == b'\n').any(|l| l == b"```") {
        return fail("an output line '```' would close its block");
    }
    let lines_in = |part: &[u8]| -> Vec<ByteString> {
        let mut lines: Vec<ByteString> =
            part.split(|&b| b == b'\n').map(ByteString::from).collect();
        lines.pop();
        lines
    };
    let mut result = Output::default();
    if let Some((_, first)) = marks.first() {
        result.preamble = lines_in(&text[..*first]);
    }
    for (index, (name, start)) in marks.iter().enumerate() {
        let end = marks.get(index + 1).map_or(text.len(), |m| m.1);
        let lines = lines_in(&text[*start..end]);
        match name {
            None => result.postamble.extend(lines),
            Some(name) => match result.functions.iter_mut().find(|(n, _)| n == name) {
                Some((_, existing)) => existing.extend(lines),
                None => result.functions.push((name.clone(), lines)),
            },
        }
    }
    Ok(result)
}

/// The fenced comment lines that hold `output`.
pub fn format_block(kind: &str, output: &[ByteString]) -> Vec<ByteString> {
    let mut lines = vec![format!("// ```{kind}").into()];
    lines.extend(output.iter().map(|l| {
        if l.is_empty() {
            "//".into()
        } else {
            bformat!("// {}", l)
        }
    }));
    lines.push(CLOSE_FENCE.into());
    lines
}

type Edit = (usize, usize, Vec<ByteString>);

/// Replace `block` by one for `output`, or insert one after line `after`. Without output the
/// block goes unless `keep` asks for an empty one.
fn edit(
    edits: &mut Vec<Edit>,
    block: &Option<OutputBlock>,
    after: Option<usize>,
    kind: &str,
    output: &[ByteString],
    keep: bool,
) {
    let lines = if !output.is_empty() || keep {
        format_block(kind, output)
    } else {
        Vec::new()
    };
    let at = after.map_or(0, |a| a + 1);
    match block {
        Some(block) => edits.push((block.first, block.last + 1, lines)),
        None if !lines.is_empty() => edits.push((at, at, lines)),
        None => {}
    }
}

/// The test file with every block replaced by `output`. A function's missing block is inserted
/// after it; blocks of functions without output, and blocks out of place, go. The preamble and
/// postamble are tracked only where the test has their block already or `preamble` and
/// `postamble` ask for one; a tracked one keeps its block even when empty.
pub fn update_text(
    test: &TestFile,
    output: &Output,
    preamble: bool,
    postamble: bool,
) -> Result<ByteString> {
    let unknown: Vec<_> = output
        .functions
        .iter()
        .filter(|(name, _)| !test.functions.iter().any(|f| &f.span.name == name))
        .map(|(name, _)| format!("@{}", name.escaped()))
        .collect();
    if !unknown.is_empty() {
        let mut unknown = unknown;
        unknown.sort();
        return fail(format!(
            "output for functions the test does not define: {}",
            unknown.join(", ")
        ));
    }
    let mut edits: Vec<Edit> = Vec::new();
    if preamble || test.preamble.is_some() {
        edit(
            &mut edits,
            &test.preamble,
            test.header_last,
            PREAMBLE,
            &output.preamble,
            true,
        );
    }
    let mut end = test.header_last;
    for function in &test.functions {
        let lines = output
            .function(&function.span.name)
            .cloned()
            .unwrap_or_default();
        edit(
            &mut edits,
            &function.block,
            Some(function.span.last),
            OUTPUT,
            &lines,
            false,
        );
        end = Some(
            function
                .block
                .as_ref()
                .map_or(function.span.last, |b| b.last),
        );
    }
    if postamble || test.postamble.is_some() {
        edit(
            &mut edits,
            &test.postamble,
            end,
            POSTAMBLE,
            &output.postamble,
            true,
        );
    }
    edits.extend(
        test.orphans
            .iter()
            .map(|o| (o.first, o.last + 1, Vec::new())),
    );
    edits.sort_by_key(|e| e.0);
    let mut result: Vec<ByteString> = Vec::new();
    let mut index = 0;
    for (first, stop, new) in edits {
        result.extend(test.lines[index..first].iter().cloned());
        result.extend(new);
        index = stop;
    }
    result.extend(test.lines[index..].iter().cloned());
    Ok(join(&result, "\n"))
}

/// `difflib.unified_diff` with three lines of context, without line terminators, and hunk
/// numbers shifted by `old_offset` and `new_offset`.
fn unified_diff(
    old: &[ByteString],
    new: &[ByteString],
    from: &ByteString,
    to: &ByteString,
    old_offset: usize,
    new_offset: usize,
) -> Vec<ByteString> {
    // Longest common subsequence, preferring earlier matches.
    let (n, m) = (old.len(), new.len());
    let mut table = vec![vec![0usize; m + 1]; n + 1];
    for i in (0..n).rev() {
        for j in (0..m).rev() {
            table[i][j] = if old[i] == new[j] {
                table[i + 1][j + 1] + 1
            } else {
                table[i + 1][j].max(table[i][j + 1])
            };
        }
    }
    // Opcodes: (tag, i1, i2, j1, j2) with tag 'e'qual or 'c'hange.
    let mut ops: Vec<(char, usize, usize, usize, usize)> = Vec::new();
    let (mut i, mut j) = (0, 0);
    while i < n || j < m {
        if i < n && j < m && old[i] == new[j] {
            let (si, sj) = (i, j);
            while i < n && j < m && old[i] == new[j] {
                i += 1;
                j += 1;
            }
            ops.push(('e', si, i, sj, j));
        } else {
            let (si, sj) = (i, j);
            while i < n || j < m {
                if i < n && j < m && old[i] == new[j] {
                    break;
                }
                if i < n && (j >= m || table[i + 1][j] >= table[i][j + 1]) {
                    i += 1;
                } else {
                    j += 1;
                }
            }
            ops.push(('c', si, i, sj, j));
        }
    }
    if ops.iter().all(|o| o.0 == 'e') {
        return Vec::new();
    }
    // Group with context, as SequenceMatcher.get_grouped_opcodes(3).
    let context = 3;
    let mut codes = ops;
    if let Some(first) = codes.first_mut()
        && first.0 == 'e'
    {
        *first = (
            'e',
            first.1.max(first.2.saturating_sub(context)),
            first.2,
            first.3.max(first.4.saturating_sub(context)),
            first.4,
        );
    }
    if let Some(last) = codes.last_mut()
        && last.0 == 'e'
    {
        *last = (
            'e',
            last.1,
            last.2.min(last.1 + context),
            last.3,
            last.4.min(last.3 + context),
        );
    }
    // Python's list of tuples.
    #[allow(clippy::type_complexity)]
    let mut groups: Vec<Vec<(char, usize, usize, usize, usize)>> = Vec::new();
    let mut group = Vec::new();
    for (tag, i1, i2, j1, j2) in codes {
        if tag == 'e' && i2 - i1 > 2 * context {
            group.push((tag, i1, (i1 + context).min(i2), j1, (j1 + context).min(j2)));
            groups.push(std::mem::take(&mut group));
            group.push((
                tag,
                i2.saturating_sub(context).max(i1),
                i2,
                j2.saturating_sub(context).max(j1),
                j2,
            ));
        } else {
            group.push((tag, i1, i2, j1, j2));
        }
    }
    if !(group.is_empty() || group.len() == 1 && group[0].0 == 'e') {
        groups.push(group);
    }
    let range = |start: usize, stop: usize, offset: usize| {
        let length = stop - start;
        let begin = start + 1 + offset;
        match length {
            0 => format!("{}", begin - 1),
            1 => format!("{begin}"),
            _ => format!("{begin},{length}"),
        }
    };
    let mut out = vec![bformat!("--- {}", from), bformat!("+++ {}", to)];
    for group in groups {
        let (first, last) = (group[0], group[group.len() - 1]);
        out.push(
            format!(
                "@@ -{} +{} @@",
                range(first.1, last.2, old_offset),
                range(first.3, last.4, new_offset)
            )
            .into(),
        );
        for (tag, i1, i2, j1, j2) in group {
            if tag == 'e' {
                out.extend(old[i1..i2].iter().map(|l| bformat!(" {}", l)));
            } else {
                out.extend(old[i1..i2].iter().map(|l| bformat!("-{}", l)));
                out.extend(new[j1..j2].iter().map(|l| bformat!("+{}", l)));
            }
        }
    }
    out
}

/// Differences between the blocks of `test` and `output`, as lines (each with its newline).
/// `actual_path` names the file `update_text` would write. With `updating`, the messages
/// describe what an update does rather than what a check finds.
pub fn check_text(
    test: &TestFile,
    output: &Output,
    path: &str,
    actual_path: &str,
    preamble: bool,
    postamble: bool,
    updating: bool,
) -> Result<Vec<ByteString>> {
    let defined = |name: &[u8]| {
        test.functions
            .iter()
            .any(|f| f.span.name.as_bytes() == name)
    };
    let known = Output {
        preamble: output.preamble.clone(),
        functions: output
            .functions
            .iter()
            .filter(|(n, _)| defined(n))
            .cloned()
            .collect(),
        postamble: output.postamble.clone(),
    };
    let updated = read_test_file(&update_text(test, &known, preamble, postamble)?)?;
    let mut problems: Vec<ByteString> = output
        .functions
        .iter()
        .filter(|(name, _)| !defined(name))
        .map(|(name, _)| bformat!("{}: output for @{}, which the test lacks\n", path, name))
        .collect();
    for orphan in &test.orphans {
        problems.push(
            format!(
                "{path}:{}: {} block out of place{}\n",
                orphan.first + 1,
                orphan.kind,
                if updating { ", removed" } else { "" }
            )
            .into(),
        );
    }
    let end = test
        .functions
        .last()
        .map_or(test.header_last, |f| Some(f.span.last));
    // Python's list of tuples.
    #[allow(clippy::type_complexity)]
    let mut parts: Vec<(
        ByteString,
        Option<usize>,
        &Option<OutputBlock>,
        &Option<OutputBlock>,
    )> = vec![(
        "preamble".into(),
        test.header_last,
        &test.preamble,
        &updated.preamble,
    )];
    for (function, new) in test.functions.iter().zip(&updated.functions) {
        parts.push((
            bformat!("@{}", function.span.name),
            Some(function.span.last),
            &function.block,
            &new.block,
        ));
    }
    parts.push(("postamble".into(), end, &test.postamble, &updated.postamble));
    for (label, anchor, expected, actual) in parts {
        match (expected, actual) {
            (None, None) => {}
            (None, Some(actual)) => problems.push(if updating {
                bformat!("{}:{}: {}: block added\n", path, actual.first + 1, label)
            } else {
                bformat!(
                    "{}:{}: {} has no output block; use --update\n",
                    path,
                    anchor.map_or(0, |a| a + 1),
                    label
                )
            }),
            (Some(expected), None) => problems.push(bformat!(
                "{}:{}: {} printed no output, {}\n",
                path,
                expected.first + 1,
                label,
                if updating {
                    "block removed"
                } else {
                    "but has a block"
                }
            )),
            (Some(expected), Some(actual)) => {
                if expected.lines == actual.lines {
                    continue;
                }
                let diff = unified_diff(
                    &test.lines[expected.first..=expected.last],
                    &updated.lines[actual.first..=actual.last],
                    &bformat!(
                        "{}:{}-{} {} expected",
                        path,
                        expected.first + 1,
                        expected.last + 1,
                        label
                    ),
                    &bformat!(
                        "{}:{}-{} {} actual",
                        actual_path,
                        actual.first + 1,
                        actual.last + 1,
                        label
                    ),
                    expected.first,
                    actual.first,
                );
                problems.extend(diff.into_iter().map(|mut l| {
                    l.push('\n');
                    l
                }));
            }
        }
    }
    Ok(problems)
}
