//! The rForsp compiler library.
//!
//! Each phase lives in its own module.  [`drivers`] threads them together and
//! the executable drives that.

pub mod diagnostics;
pub mod interner;
pub mod runtime;

pub mod lexer;
pub mod lowering;
pub mod parser;
pub mod sir;
pub mod source;
pub mod verification;

pub mod context;
pub mod drivers;
pub mod log;

pub mod helper;
pub(crate) use helper::u32_index;
