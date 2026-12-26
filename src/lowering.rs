//! Lowering
//!
//! This phase walks parsed [`HirForm`][crate::parser::HirForm]s and produces an
//! equivalent [`Module`][crate::sir::Module].

mod env;

mod error;
pub use error::{LoweringError, LoweringErrorKind};

mod lower;
pub use lower::lower;
