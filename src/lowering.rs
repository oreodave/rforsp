//! Lowering
//!
//! This phase walks parsed [`HirForm`][crate::parser::HirForm]s and produces an
//! equivalent [`sir::Module`].

mod env;

mod error;
pub use error::{LoweringError, LoweringErrorKind};

mod lower;
pub use lower::lower;
