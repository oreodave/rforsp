//! Types of [`Effect`], which can be considered as the type of pure functions
//! between ρ → σ where ρ,σ are [`Row`]s.
//!
//! Some [`Effect`]s may have additional [`Constraint`]s ([`ConstrainedEffect`])
//! or have quantifications on variables ([`QuantifiedEffect`]).

use crate::verification::types::{
    Constraint, Row, RowVar, Term, TypeVar, solver::Supply,
};

/// The effect of executing something (a closure, primitive, block, etc),
/// determined by how it transforms some input [`Row`] to an output [`Row`].
#[derive(Default, Debug, PartialEq, Eq, Clone)]
pub struct Effect {
    /// Required input stack.
    pub input: Row,
    /// Expected output stack.
    pub output: Row,
}

/// An [`Effect`] which has a sequence of [`Constraint`]s that must hold.
#[derive(Debug, PartialEq, Eq, Clone, Default)]
pub struct ConstrainedEffect {
    /// [`Effect`].
    effect: Effect,
    /// [`Constraint`]s that must hold for [`Effect`] to be valid.
    constraints: Vec<Constraint>,
}

/// An [`Effect`] quantified by [`InferenceVariable`]s.
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct QuantifiedEffect {
    /// Quantified variables i.e. ∀ v₁...vₙ.
    pub variables: Vec<InferenceVariable>,
    /// An [`Effect`] under some [`Constraint`]s
    pub effect: ConstrainedEffect,
}

/// Types of unknowns within the rFST solver.
#[derive(Debug, PartialEq, Eq, Copy, Clone)]
pub enum InferenceVariable {
    /// Type variable.
    Type(TypeVar),
    /// Row variable.
    Row(RowVar),
}

impl ConstrainedEffect {
    /// Construct a new [`ConstrainedEffect`].
    fn new() -> Self {
        Self::default()
    }

    /// Add a [`Constraint`].
    fn add_constraint(&mut self, constr: Constraint) {
        self.constraints.push(constr);
    }

    /// Push given [`Term`] onto the `output`.
    fn push_type(&mut self, x: Term) {
        self.effect.output.push(x);
    }

    /// Pop a [`Term`] off the `output`.
    fn pop_type(&mut self, supply: &mut Supply) -> Term {
        if let Some(value) = self.effect.output.pop() {
            // Happy ending!
            value
        } else {
            // Bad route - we've got to setup an abstract row.
            let row_var = supply.new_row();
            let type_var = supply.new_type();

            let before = Row::open(row_var, vec![type_var.into()]);
            let after = Row::singular_prefix(row_var);
            // Replace the `output` stack with `after` and get back the state of
            // the stack so we can constrain it against `before`.
            let stack = std::mem::replace(&mut self.effect.output, after);
            self.add_constraint(Constraint::RowEq(stack, before));

            type_var.into()
        }
    }
}
