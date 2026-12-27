//! Constraint solver.
//!
//! The constraint solver manages a system of rFST equations then attempts to
//! "solve" them.

use crate::{
    helper::IdCounter,
    verification::types::{Constraint, Row, RowVar, TypeVar, ValueType},
};

/// The results of analysing some [`Module`][crate::sir::Module].
#[derive(Debug, Default)]
pub struct Analysis {
    /// Supply for new type/row variables.
    supply: Supply,
    /// Current input row.
    input: Row,
    /// Current output row.
    output: Row,
    /// [`Constraint`]s generated during the solution process.
    constraints: Vec<Constraint>,
}

impl Analysis {
    /// Construct a new [`Analysis`].
    fn new() -> Self {
        Self::default()
    }

    /// Add a [`Constraint`].
    fn add_constraint(&mut self, constr: Constraint) {
        self.constraints.push(constr);
    }

    /// Push given [`ValueType`] onto the `output` stack.
    fn push_type(&mut self, x: ValueType) {
        self.output.suffix.push(x);
    }

    /// Pop a [`ValueType`] off the `output` stack.
    fn pop_type(&mut self) -> ValueType {
        if let Some(value) = self.output.pop() {
            // Happy ending!
            value
        } else {
            // Bad route - we've got to setup an abstract row.
            let row_var = self.supply.rows.allocate();
            let type_var = self.supply.types.allocate();

            let before = Row::open(row_var, vec![type_var.into()]);
            let after = Row::singular_prefix(row_var);
            // Replace the `output` stack with `after` and get back the state of
            // the stack so we can constrain it against `before`.
            let stack = std::mem::replace(&mut self.output, after);
            self.add_constraint(Constraint::RowEq(stack, before));

            type_var.into()
        }
    }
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
