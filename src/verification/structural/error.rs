//! Errors generated during structural checking.

use crate::{
    runtime::{PrimitiveId, RuntimeVariableId},
    sir::{BlockId, BodyId, CaptureId, DatumId, LocalId},
    source::SyntaxId,
};
use std::panic::Location;

/// A structural failure and the locations relevant to reporting it.
#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub struct StructuralError {
    /// Validated syntax origin, when one is available.
    pub origin: Option<SyntaxId>,
    /// Structural failure.
    pub kind: StructuralErrorKind,
    /// Location in the compiler where the checker detected the error.
    pub detected_at: &'static Location<'static>,
}

impl StructuralError {
    /// Record a failure at the caller. Any supplied origin must already be valid.
    #[track_caller]
    pub const fn new(
        kind: StructuralErrorKind,
        origin: Option<SyntaxId>,
    ) -> Self {
        Self {
            origin,
            kind,
            detected_at: Location::caller(),
        }
    }
}

/// A structural defect found in SIR.
#[derive(Debug, Copy, Clone, PartialEq, Eq)]
pub enum StructuralErrorKind {
    /// A work item references a missing body.
    Body {
        /// Referenced body.
        body: BodyId,
    },
    /// A work item references a missing block in a body.
    Block {
        /// Referenced body.
        body: BodyId,
        /// Referenced block.
        block: BlockId,
    },
    /// An instruction references a missing datum.
    Datum {
        /// Referenced datum.
        datum: DatumId,
    },
    /// An instruction references a missing local in a body.
    Local {
        /// Referenced body.
        body: BodyId,
        /// Referenced local.
        local: LocalId,
    },
    /// An instruction references a missing capture in a body.
    Capture {
        /// Referenced body.
        body: BodyId,
        /// Referenced capture.
        capture: CaptureId,
    },
    /// An instruction references a missing primitive.
    Primitive {
        /// Referenced primitive.
        primitive: PrimitiveId,
    },
    /// An instruction references a missing runtime variable.
    RuntimeVariable {
        /// Referenced variable.
        variable: RuntimeVariableId,
    },
    /// A block has a different number of instructions and origins.
    OriginCount {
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
        /// Invalid syntax ID, used only as diagnostic context.
        origin: SyntaxId,
        /// Referenced body.
        body: BodyId,
        /// Referenced block.
        block: BlockId,
    },
}
