//! The terms in the algebra of rForsp's type system.
//!
//! This algebra is the instrument that permits verification to construct and
//! solve constraint equations on instructions, blocks, and bodies.

use crate::{
    define_id,
    verification::types::{Effect, EffectId, EffectScheme, SchemeId},
};

define_id!(pub TypeVar);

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
    Closure(EffectId),
    /// A recursive closure with some [`Effect`].
    RecursiveClosure(EffectId),
    /// A sum type between multiple [`Term`]s.
    Alternative(Vec<Self>),
    /// [`SchemeId`] attached to some [`EffectScheme`].
    QuantifiedEffect(SchemeId),
}

impl From<TypeVar> for Term {
    fn from(x: TypeVar) -> Self {
        Self::Var(x)
    }
}
