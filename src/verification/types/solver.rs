//! Constraint solver.
//!
//! The constraint solver manages a system of rFST equations then attempts to
//! "solve" them.

use crate::{
    helper::IdCounter,
    verification::types::{Constraint, Row, RowVar, TypeVar},
};

/// System of constraint equations.
#[derive(Debug, Default)]
pub struct Solver {
    /// Supply for new type/row variables.
    supply: Supply,
    /// Current input row.
    input: Row,
    /// Current output row.
    output: Row,
    /// Constraints recorded within solver.
    constraints: Vec<Constraint>,
    // closure bodies: ?
}

/// A generator for type and row variables.
#[derive(Debug, Default)]
pub struct Supply {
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
