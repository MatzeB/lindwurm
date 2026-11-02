//! Per-function x86 choices (Python's `x86/policy.py`), the part the ported passes use: the
//! subtarget features and the size attributes, from the function's LLVM attributes.
use super::features::{Features, subtarget_features};

#[derive(Clone, Debug)]
pub struct X86Policy {
    pub features: Features,
    /// Expand constant-size memcmp/bcmp calls; off with `minsize`, as LLVM's ExpandMemCmp.
    pub expand_memcmp: bool,
    /// Calls in tail position may become tail jumps; `"disable-tail-calls"="true"` leaves only
    /// `musttail` ones.
    pub tail_calls: bool,
    /// `optsize` or `minsize`: smaller store budgets for inlined memory operations.
    pub optimize_for_size: bool,
    /// Turn expensive integer-conditioned FP selects into conditional work; off for size.
    pub select_diamonds: bool,
    /// Jump tables for switches; `"no-jump-tables"="true"` turns them off.
    pub jump_tables: bool,
    /// The share of a jump table's range that must be cases, as LLVM's
    /// getMinimumJumpTableDensity(): 10%, or 40% when optimizing for size.
    pub jump_table_density: f64,
}

/// The attributes of a function's text (`nounwind "target-cpu"="x86-64"`), as name and value.
fn attribute_list(text: &str) -> Vec<(String, Option<String>)> {
    let bytes = text.as_bytes();
    let mut i = 0;
    let mut out = Vec::new();
    let quoted = |i: &mut usize| {
        *i += 1;
        let mut value = Vec::new();
        while *i < bytes.len() && bytes[*i] != b'"' {
            if bytes[*i] == b'\\' && *i + 1 < bytes.len() {
                *i += 1;
            }
            value.push(bytes[*i]);
            *i += 1;
        }
        *i += 1;
        String::from_utf8_lossy(&value).into_owned()
    };
    while i < bytes.len() {
        if bytes[i].is_ascii_whitespace() {
            i += 1;
        } else if bytes[i] == b'"' {
            let name = quoted(&mut i);
            let value = (bytes.get(i) == Some(&b'=') && bytes.get(i + 1) == Some(&b'"')).then(|| {
                i += 1;
                quoted(&mut i)
            });
            out.push((name, value));
        } else {
            let start = i;
            while i < bytes.len() && !bytes[i].is_ascii_whitespace() && bytes[i] != b'(' {
                i += 1;
            }
            out.push((text[start..i].to_string(), None));
            if bytes.get(i) == Some(&b'(') {
                let mut depth = 0;
                while i < bytes.len() {
                    depth += i32::from(bytes[i] == b'(') - i32::from(bytes[i] == b')');
                    i += 1;
                    if depth == 0 {
                        break;
                    }
                }
            }
        }
    }
    out
}

impl X86Policy {
    /// The policy of a function with these attributes (`MIFunction::attributes`).
    pub fn from_attributes(attributes: Option<&str>) -> Result<Self, String> {
        let mut target_cpu = "generic".to_string();
        let mut tune_cpu = None;
        let mut feature_string = String::new();
        let mut minsize = false;
        let mut tail_calls = true;
        let mut optsize = false;
        let mut jump_tables = true;
        for (name, value) in attribute_list(attributes.unwrap_or("")) {
            match (name.as_str(), value) {
                ("target-cpu", Some(value)) => target_cpu = value,
                ("tune-cpu", Some(value)) => tune_cpu = Some(value),
                ("target-features", Some(value)) => feature_string = value,
                ("minsize", None) => {
                    minsize = true;
                    optsize = true;
                }
                ("optsize", None) => optsize = true,
                ("no-jump-tables", Some(value)) => jump_tables = value == "false",
                ("disable-tail-calls", Some(value)) => tail_calls = value != "true",
                _ => {}
            }
        }
        // As X86TargetMachine: "x86-64" asks for generic tuning unless a tune-cpu says otherwise.
        let tune_cpu = tune_cpu.unwrap_or_else(|| {
            if target_cpu == "x86-64" {
                "generic".into()
            } else {
                target_cpu.clone()
            }
        });
        Ok(Self {
            features: subtarget_features(&target_cpu, &tune_cpu, &feature_string)?,
            expand_memcmp: !minsize,
            tail_calls,
            optimize_for_size: optsize,
            select_diamonds: !optsize,
            jump_tables,
            jump_table_density: if optsize { 0.4 } else { 0.1 },
        })
    }
}
