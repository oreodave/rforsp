//! The terms in the algebra of rForsp's type system.
//!
//! This algebra is the instrument that permits verification to construct and
//! solve constraint equations on instructions, blocks, and bodies.

use crate::{
    define_id,
    verification::types::{Effect, QuantifiedEffect},
};

define_id!(pub TypeVar);
define_id!(pub RowVar);

/// Terms (in the type theory sense) within rFST.
#[derive(Debug, PartialEq, Eq, Clone)]
pub enum Term {
    /// Symbols.
    Sym,
    /// Integers.
    Integer,
    /// Lists.
    List,
    /// Vectors (datum position).
    Vector,
    /// Type that is to-be-resolved.
    Var(TypeVar),
    /// A closure with some [`Effect`].
    Closure(Box<Effect>),
    /// A recursive closure with some [`Effect`].
    RecursiveClosure(Box<Effect>),
    /// A sum type between multiple [`Term`]s.
    Alternative(Vec<Self>),
    /// [`QuantifiedEffect`].
    QuantifiedEffect(QuantifiedEffect),
}

impl From<TypeVar> for Term {
    fn from(x: TypeVar) -> Self {
        Self::Var(x)
    }
}
