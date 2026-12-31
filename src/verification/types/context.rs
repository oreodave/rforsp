//! Generalised context for the type verifier, used when generating and solving
//! contraint equations.

use crate::{
    define_id,
    helper::{IdCounter, Table},
    verification::types::{
        Constraint, Effect, EffectScheme, Row, RowVar, Term, TypeVar,
    },
};

define_id!(pub EffectId);
define_id!(pub SchemeId);

/// A generalised context for constraint generation and solving.
#[derive(Default)]
pub struct Context {
    /// [`Bindings`].
    bindings: Bindings,
    /// [`Table`] associating [`EffectId`] with [`Effect`].
    effect: Table<EffectId, Effect>,
    /// [`Table`] associating [`SchemeId`] with [`EffectScheme`].
    qeffect: Table<SchemeId, EffectScheme>,
    /// Sequence of [`Constraint`]s.
    constraints: Vec<Constraint>,
}

/// Table managing unknown [`TypeVar`]s and [`RowVar`]s, associating them to
/// [`Term`]s and [`Row`]s.
#[derive(Default)]
pub struct Bindings {
    /// [`TypeVar`] table.
    pub types: Table<TypeVar, Option<Term>>,
    /// [`RowVar`] table.
    pub rows: Table<RowVar, Option<Row>>,
}
