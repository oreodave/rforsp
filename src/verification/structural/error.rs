//! Errors generated during structural checking.

use crate::{
    runtime::{PrimitiveId, RuntimeVariableId},
    sir::{BlockId, BodyId, CaptureId, DatumId, LocalId},
    source::SyntaxId,
};

/// A malformed reference found in SIR.
#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub enum StructuralError {
    /// A work item references a missing body.
    Body {
        /// Origin that led to this work item, if any.
        origin: Option<SyntaxId>,
        /// Referenced body.
        body: BodyId,
    },
    /// A work item references a missing block in a body.
    Block {
        /// Origin that led to this work item, if any.
        origin: Option<SyntaxId>,
        /// Referenced body.
        body: BodyId,
        /// Referenced block.
        block: BlockId,
    },
    /// An instruction references a missing datum.
    Datum {
        /// Origin of the instruction.
        origin: SyntaxId,
        /// Referenced datum.
        datum: DatumId,
    },
    /// An instruction references a missing local in a body.
    Local {
        /// Origin of the instruction.
        origin: SyntaxId,
        /// Referenced body.
        body: BodyId,
        /// Referenced local.
        local: LocalId,
    },
    /// An instruction references a missing capture in a body.
    Capture {
        /// Origin of the instruction.
        origin: SyntaxId,
        /// Referenced body.
        body: BodyId,
        /// Referenced capture.
        capture: CaptureId,
    },
    /// An instruction references a missing primitive.
    Primitive {
        /// Origin of the instruction.
        origin: SyntaxId,
        /// Referenced primitive.
        primitive: PrimitiveId,
    },
    /// An instruction references a missing runtime variable.
    RuntimeVariable {
        /// Origin of the instruction.
        origin: SyntaxId,
        /// Referenced variable.
        variable: RuntimeVariableId,
    },
    /// A block has a different number of instructions and origins.
    OriginCount {
        /// Origin that led to this work item, if any.
        origin: Option<SyntaxId>,
        /// Referenced body.
        body: BodyId,
        /// Referenced block.
        block: BlockId,
        /// Number of instructions in the block.
        instructions: usize,
        /// Number of instruction origins in the block.
        origins: usize,
    },
    /// An SIR origin references no entry in the source table.
    InvalidOrigin {
        /// Origin of the instruction.
        origin: SyntaxId,
        /// Referenced body.
        body: BodyId,
        /// Referenced block.
        block: BlockId,
    },
}
