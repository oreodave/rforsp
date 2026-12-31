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
pub struct Context {
    /// [`Supply`].
    supply: Supply,
    /// [`Table`] associating [`EffectId`] with [`Effect`].
    effect: Table<EffectId, Effect>,
    /// [`Table`] associating [`SchemeId`] with [`EffectScheme`].
    qeffect: Table<SchemeId, EffectScheme>,
    /// Sequence of [`Constraint`]s.
    constraints: Vec<Constraint>,
    /// Generated [`Bindings`].
    bindings: Bindings,
}

/// Table of established bindings between for both [`TypeVar`] and [`RowVar`].
#[derive(Default)]
pub struct Bindings {
    /// [`TypeVar`] table.
    types: Table<TypeVar, Term>,
    /// [`RowVar`] table.
    rows: Table<RowVar, Row>,
}

/// A generator for type and row variables.
#[derive(Debug, Default)]
struct Supply {
    /// Generator for new type variables.
    types: IdCounter<TypeVar>,
    /// Generator for new row variables.
    rows: IdCounter<RowVar>,
}

impl Supply {
    /// Construct an empty supply.
    #[must_use]
    pub fn new() -> Self {
        Self::default()
    }

    /// Introduce a new unknown value type.
    pub fn new_type(&mut self) -> TypeVar {
        self.types.allocate()
    }

    /// Introduce a new unknown stack row.
    pub fn new_row(&mut self) -> RowVar {
        self.rows.allocate()
    }
}
