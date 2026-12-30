//! LLVM inline assembly syntax and passing asm goto results to successor blocks.
use crate::bytes::ByteString;
use crate::ir::ValueId;
use crate::mir::{ClassConstraint, Context, FixedRegister, Type};
use crate::x86::registers::{Register, RegisterUnits};

/// One comma-separated entry of LLVM's constraint string.
#[derive(Clone, Debug)]
pub struct Constraint<C> {
    pub memory_alternative: bool,
    pub output: bool,
    pub indirect: bool,
    pub early_clobber: bool,
    /// A digit: the output this input shares a register with.
    pub tied: Option<usize>,
    /// `{ax}`, or a letter naming one register such as `a`.
    pub register: Option<Register>,
    pub codes: String,
    /// `^Ws`: a symbol with a constant addend, or a block label.
    pub symbolic: bool,
    /// The condition of a flag output, `{@ccz}`.
    pub condition: Option<C>,
    /// `!i`: an indirect destination of `callbr`, which takes no argument.
    pub label: bool,
}

#[derive(Clone, Debug)]
pub struct Constraints<C> {
    pub memory_clobber: bool,
    pub operands: Vec<Constraint<C>>,
    pub clobbers: RegisterUnits,
}

impl<C> Default for Constraints<C> {
    fn default() -> Self {
        Self {
            memory_clobber: false,
            operands: vec![],
            clobbers: RegisterUnits::EMPTY,
        }
    }
}

impl<C> Default for Constraint<C> {
    fn default() -> Self {
        Self {
            output: false,
            early_clobber: false,
            indirect: false,
            tied: None,
            register: None,
            codes: String::new(),
            symbolic: false,
            condition: None,
            label: false,
            memory_alternative: false,
        }
    }
}

fn split_prefix(entry: &str) -> (&str, &str) {
    let rest = entry.trim_start_matches(['=', '+', '&', '*', '%']);
    entry.split_at(entry.len() - rest.len())
}

/// Only inline assembly diagnostics rule out a column. A malformed call or
/// a representation error must still stop selection.
pub(crate) enum ColumnError {
    Reject(String),
    Fatal(&'static str),
}

impl From<String> for ColumnError {
    fn from(reason: String) -> Self {
        Self::Reject(reason)
    }
}

impl From<ColumnError> for String {
    fn from(error: ColumnError) -> String {
        match error {
            ColumnError::Reject(reason) => reason,
            ColumnError::Fatal(reason) => reason.into(),
        }
    }
}

type Codes<C> = fn(&mut Constraints<C>, &mut Constraint<C>, &str, &str) -> Result<(), String>;

pub(crate) struct ConstraintParser<C> {
    pub register: fn(&str) -> Result<Register, String>,
    pub clobber: fn(&str) -> Result<RegisterUnits, String>,
    pub codes: Codes<C>,
}
impl<C> ConstraintParser<C> {
    /// Choose the cheapest usable column, keeping the first on a tie.
    /// A score of None accepts the column immediately.
    pub(crate) fn parse(
        &self,
        text: &str,
        mut score: impl FnMut(&mut Constraints<C>) -> Result<Option<usize>, ColumnError>,
    ) -> Result<Constraints<C>, String> {
        if text.is_empty() {
            return Ok(Constraints::default());
        }
        if !text.contains('|') {
            return self.column(text.split(','));
        }
        let count = text
            .split(',')
            .find(|s| s.contains('|'))
            .unwrap()
            .split('|')
            .count();
        // Only the empty constraint string has no operands. Even a single
        // empty alternative needs an entry in its column.
        let mut columns = vec![Vec::new(); count];
        for entry in text.split(',') {
            let (prefix, rest) = split_prefix(entry);
            let shared = rest.starts_with(['~', '!'])
                || (!rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()));
            let mut codes = rest.split('|');
            if !shared {
                let n = codes.clone().count();
                if n != count {
                    return Err(format!(
                        "inline asm constraint '{entry}' has {n} alternatives, expected {count} in '{text}'"
                    ));
                }
            }
            for column in &mut columns {
                let code = if shared { rest } else { codes.next().unwrap() };
                column.push(format!("{prefix}{code}"));
            }
        }

        let mut best = None;
        let mut errors = Vec::new();
        for column in &columns {
            let trial = self
                .column(column.iter().map(String::as_str))
                .map_err(ColumnError::Reject)
                .and_then(|mut candidate| Ok((score(&mut candidate)?, candidate)));
            match trial {
                Ok((None, candidate)) => return Ok(candidate),
                Ok((Some(cost), candidate)) => {
                    if best.as_ref().is_none_or(|(old, _, _)| cost < *old) {
                        best = Some((cost, candidate, column));
                    }
                }
                Err(ColumnError::Reject(reason)) => {
                    if !errors.contains(&reason) {
                        errors.push(reason);
                    }
                }
                Err(ColumnError::Fatal(reason)) => return Err(reason.into()),
            }
        }
        let (_, mut chosen, winner) = best.ok_or_else(|| {
            format!(
                "inline asm constraint '{text}' has no usable alternative: {}",
                errors.join("; ")
            )
        })?;
        // A spill can change one binding only if every other row stays legal.
        // Two independent changes might not have a column together.
        for column in &columns {
            let mut changes = column
                .iter()
                .zip(winner)
                .enumerate()
                .filter(|(_, (a, b))| a != b);
            if let Some((i, (code, _))) = changes.next()
                && changes.next().is_none()
                && code.trim_start_matches('%') == "m"
            {
                let operand = column
                    .iter()
                    .take(i)
                    .filter(|row| !row.starts_with('~'))
                    .count();
                chosen.operands[operand].memory_alternative = true;
                break;
            }
        }
        Ok(chosen)
    }

    fn column<'a>(&self, entries: impl Iterator<Item = &'a str>) -> Result<Constraints<C>, String> {
        let mut result = Constraints::default();
        for entry in entries {
            if entry.starts_with('~') {
                if !(entry.starts_with("~{") && entry.ends_with('}')) {
                    return Err(format!("inline asm clobber {entry}"));
                }
                result.memory_clobber |= entry[2..entry.len() - 1].eq_ignore_ascii_case("memory");
                result.clobbers = result
                    .clobbers
                    .union(&(self.clobber)(&entry[2..entry.len() - 1])?);
                continue;
            }
            let (prefix, rest) = split_prefix(entry);
            let mut constraint = Constraint {
                output: prefix.contains(['=', '+']),
                early_clobber: prefix.contains('&'),
                indirect: prefix.contains('*'),
                ..Default::default()
            };
            if rest == "!i"
                && !(constraint.output || constraint.indirect || constraint.early_clobber)
            {
                constraint.label = true;
            } else if !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()) {
                constraint.tied = Some(
                    rest.parse()
                        .map_err(|_| format!("inline asm constraint {entry}"))?,
                );
            } else if rest.starts_with('{')
                && rest.ends_with('}')
                && !rest.starts_with("{@cc")
                && !rest.contains('|')
            {
                constraint.register = Some((self.register)(&rest[1..rest.len() - 1])?);
            } else {
                (self.codes)(&mut result, &mut constraint, rest, entry)?;
            }
            result.operands.push(constraint);
        }
        Ok(result)
    }
}

type RenderOperand<'a> = dyn FnMut(usize, Option<&str>) -> Result<ByteString, String> + 'a;

/// Expand numbered operands, special substitutions and dialect alternatives.
pub(crate) fn expand_template(
    template: &[u8],
    operand: &mut RenderOperand<'_>,
    unique_id: usize,
    comment: &str,
    private: &str,
    selected: u32,
    drop_dollar: bool,
) -> Result<ByteString, String> {
    let bytes = template;
    // The ASCII text of `bytes[from..to]`, which holds only digits or letters.
    let ascii = |from: usize, to: usize| std::str::from_utf8(&bytes[from..to]).unwrap_or_default();
    let mut pieces = ByteString::new();
    let mut position = 0;

    // Inside `$(att$|intel$)`: the variant the text belongs to.
    let mut variant: Option<u32> = None;
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] != b'$' || i + 1 >= bytes.len() {
            i += 1;
            continue;
        }
        let start = i;
        // What follows the dollar sign: (end, number, braced, modifier, dollar, marker)
        let next = bytes[i + 1];
        let mut number: Option<usize> = None;
        let mut braced: Option<&str> = None;
        let mut modifier: Option<&str> = None;
        let mut dollar = false;
        let mut marker: Option<u8> = None;
        let end;
        if next.is_ascii_digit() {
            let mut j = i + 1;
            while j < bytes.len() && bytes[j].is_ascii_digit() {
                j += 1;
            }
            number = Some(
                ascii(i + 1, j)
                    .parse()
                    .map_err(|_| "inline asm operand number")?,
            );
            end = j;
        } else if next == b'{' {
            let mut j = i + 2;
            while j < bytes.len() && bytes[j].is_ascii_digit() {
                j += 1;
            }
            let digits = ascii(i + 2, j);
            let mut m = None;
            let mut k = j;
            if k < bytes.len() && bytes[k] == b':' {
                let mut l = k + 1;
                while l < bytes.len() && bytes[l].is_ascii_alphabetic() {
                    l += 1;
                }
                if l > k + 1 {
                    m = Some(ascii(k + 1, l));
                    k = l;
                }
            }
            if k < bytes.len() && bytes[k] == b'}' {
                braced = Some(digits);
                modifier = m;
                end = k + 1;
            } else {
                i += 1;
                continue;
            }
        } else if next == b'$' {
            dollar = true;
            end = i + 2;
        } else if matches!(next, b'(' | b'|' | b')') {
            marker = Some(next);
            end = i + 2;
        } else {
            i += 1;
            continue;
        }
        if variant.is_none_or(|v| v == selected) {
            pieces.push_bytes(&bytes[position..start]);
        }
        position = end;
        i = end;
        if let Some(marker) = marker {
            variant = match marker {
                b'(' => Some(0),
                b'|' => Some(variant.unwrap_or(0) + 1),
                _ => None,
            };
            continue;
        }
        if variant.is_some_and(|v| v != selected) {
            continue;
        }
        if dollar {
            if !drop_dollar {
                pieces.push('$');
            }
        } else if let Some(number) = number {
            pieces.push_bytes(&operand(number, None)?);
        } else if let Some(digits) = braced.filter(|d| !d.is_empty()) {
            pieces.push_bytes(&operand(
                digits.parse().map_err(|_| "inline asm operand number")?,
                modifier,
            )?);
        } else {
            match modifier {
                Some("uid") => pieces.push_str(&unique_id.to_string()),
                Some("comment") => pieces.push_str(comment),
                Some("private") => pieces.push_str(private),
                other => return Err(format!("inline asm template ${{:{}}}", other.unwrap_or(""))),
            }
        }
    }
    if variant.is_none_or(|v| v == selected) {
        pieces.push_bytes(&bytes[position..]);
    }
    Ok(pieces)
}

/// Pass asm goto results through successor arguments. Only outgoing edges
/// of the terminator can use its results directly.
pub(crate) fn pass_results(cx: &mut Context, block: crate::ir::BlockId, results: &[ValueId]) {
    let mut construct = crate::ir::ssa_construction::SSAConstruct::new_sealed();
    let types: Vec<Type> = results
        .iter()
        .map(|&r| argument_type(&cx.value(r).ty))
        .collect();
    for (index, &result) in results.iter().enumerate() {
        construct.write(block, index, result);
    }
    for edge in cx.block(block).outgoing().to_vec() {
        let dest = cx.edge(edge).dest;
        if cx.block(dest).incoming().len() != 1 {
            continue;
        }
        for (index, &result) in results.iter().enumerate() {
            let argument = cx.add_argument(dest, types[index].clone());
            cx.add_operand(crate::ir::OperandOwner::Edge(edge), Some(result));
            construct.write(dest, index, argument);
        }
    }
    for (index, &result) in results.iter().enumerate() {
        for use_ in cx.value(result).uses().to_vec() {
            let user_block = match cx.operand(use_).owner {
                crate::ir::OperandOwner::Edge(edge) => {
                    let source = cx.edge(edge).source;
                    if source == block {
                        continue;
                    }
                    source
                }
                crate::ir::OperandOwner::Operation(owner) => {
                    let user = cx.operation(owner).block.expect("a placed user");
                    assert_ne!(user, block);
                    user
                }
            };
            let value = construct.read(cx, user_block, index, types[index].clone());
            cx.set_operand(use_, Some(value));
        }
    }
}

/// The type of an argument that takes a result of type `ty`, without its tie or early clobber.
fn argument_type(ty: &Type) -> Type {
    match ty {
        Type::Register(fixed) => Type::Register(FixedRegister {
            register: fixed.register,
            subregister: fixed.subregister,
            early_clobber: false,
        }),
        Type::Class(class) => {
            let mut argument = ClassConstraint::new(class.class);
            argument.subregister = class.subregister;
            Type::Class(argument)
        }
        other => other.clone(),
    }
}
