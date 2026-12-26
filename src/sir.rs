//! The Stack based Intermediate Representation data model.
//!
//! This is the essential definition of the SIR.

mod inst;
pub use inst::{ClosureMode, Instruction, Target};

mod block;
pub use block::{Block, BlockId, Terminator, TerminatorKind};

mod body;
pub use body::{Body, CaptureId, CaptureSource, LocalId};

mod module;
pub use module::{BodyId, Datum, DatumId, Module};
