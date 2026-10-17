//! Module-owned expression construction and checked payload edits.
use super::super::{DebugExpression, DebugNodeKind, DebugSymbolKind};
use super::*;

impl Module {
    /// Snapshot native DIExpression words. Other metadata kinds return None;
    /// forward shells report BrokenLink. No source parsing or formatting occurs.
    pub fn debug_expression(&self, node: MetadataId) -> Result<Option<DebugExpression>, IrError> {
        let data = self
            .metadata_node(node)?
            .data
            .as_ref()
            .ok_or(IrError::BrokenLink)?;
        let MetadataNodeData::Specialized {
            kind: DebugNodeKind::Expression,
            fields,
        } = data
        else {
            return Ok(None);
        };
        let mut elements = vec![];
        for (name, value) in fields {
            if name.is_some() {
                return Err(IrError::InvalidMetadata);
            }
            let word = match value {
                MetadataValue::Integer(value) => {
                    value.as_bigint().to_u64().ok_or(IrError::InvalidMetadata)?
                }
                MetadataValue::Symbols(words)
                    if words.len() == 1
                        && matches!(
                            words[0].kind(),
                            DebugSymbolKind::Operation
                                | DebugSymbolKind::Encoding
                                | DebugSymbolKind::Integer
                        ) =>
                {
                    words[0].value()
                }
                _ => return Err(IrError::InvalidMetadata),
            };
            elements.push(word);
        }
        Ok(Some(DebugExpression::from_elements(elements)))
    }

    /// Construct a fresh ordinary context-owned DIExpression. Known complete
    /// streams get symbolic opcode tags; raw unknown/truncated words are retained
    /// numerically. This does not execute or fully validate expression semantics.
    pub fn add_debug_expression(
        &mut self,
        expression: DebugExpression,
    ) -> Result<MetadataId, IrError> {
        self.add_inline_metadata(false, expression_metadata_data(expression))
    }

    /// Define a source-numbered expression or complete its forward reference
    /// through the ordinary checked metadata-definition API.
    pub fn define_debug_expression(
        &mut self,
        number: u64,
        distinct: bool,
        expression: DebugExpression,
    ) -> Result<MetadataId, IrError> {
        self.define_metadata(number, distinct, expression_metadata_data(expression))
    }

    /// Fill an inline shell or replace an expression, preserving metadata ID,
    /// number, distinctness and publication. Other installed kinds are rejected.
    /// Equal numeric words are no-ops, retaining original symbolic spelling and
    /// hints. Real edits use the checked generic metadata transaction.
    pub fn set_debug_expression(
        &mut self,
        node: MetadataId,
        expression: DebugExpression,
    ) -> Result<(), IrError> {
        let original = self.metadata_node(node)?;
        if original.data.is_some() {
            let old = self
                .debug_expression(node)?
                .ok_or(IrError::InvalidMetadata)?;
            if old == expression {
                return Ok(());
            }
        }
        let distinct = original.distinct;
        self.set_metadata_data(node, distinct, expression_metadata_data(expression))
    }
}

fn expression_metadata_data(expression: DebugExpression) -> MetadataNodeData {
    let fields = if let Ok(operations) = expression.operations() {
        operations
            .into_iter()
            .flat_map(|operation| {
                let mut words = vec![(None, MetadataValue::Symbols(vec![operation.opcode()]))];
                words.extend(
                    operation
                        .arguments()
                        .iter()
                        .map(|&argument| (None, MetadataValue::Integer(argument.into()))),
                );
                words
            })
            .collect()
    } else {
        expression
            .elements()
            .iter()
            .map(|&word| (None, MetadataValue::Integer(word.into())))
            .collect()
    };
    MetadataNodeData::Specialized {
        kind: DebugNodeKind::Expression,
        fields,
    }
}
