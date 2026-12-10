//! What analyses say about MIR, printed along with it (Python `mir/notes.py`): lines of text for
//! blocks and operations, printed under the block's label or after the operation as comment
//! lines headed by the analysis's short name. The printed MIR still parses, and a `.mi` test
//! checks the notes like the rest of its output.

use crate::hash::HashMap;
use crate::ir::{BlockId, OperationId};

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum NoteItem {
    Block(BlockId),
    Operation(OperationId),
}

/// Lines about blocks and operations of one function.
#[derive(Debug, Default)]
pub struct Notes {
    lines: HashMap<NoteItem, Vec<String>>,
}

impl Notes {
    pub fn add(&mut self, item: NoteItem, line: impl Into<String>) {
        self.lines.entry(item).or_default().push(line.into());
    }
    pub fn lines(&self, item: NoteItem) -> &[String] {
        self.lines.get(&item).map_or(&[], Vec::as_slice)
    }
}

/// The notes of the analyses a run asked for, each with its short name.
pub type NoteSet = [(String, Notes)];

/// The comment lines for `item`, each analysis's lines in order.
pub fn write_notes(out: &mut crate::bytes::ByteString, notes: &NoteSet, item: NoteItem) {
    for (name, notes) in notes {
        for line in notes.lines(item) {
            out.push_str("    // ");
            out.push_str(name);
            out.push_str(": ");
            out.push_str(line);
            out.push('\n');
        }
    }
}
