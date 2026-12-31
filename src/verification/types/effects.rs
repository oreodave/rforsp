//! Types of [`Effect`], which can be considered as the type of pure functions
//! between ρ → σ where ρ,σ are [`Row`]s.
//!
//! Some [`Effect`]s may have additional [`Constraint`]s and quantifications on
//! variables ([`QuantifiedEffect`]).

use crate::verification::types::{Constraint, Row, RowVar, Term, TypeVar};

/// The effect of executing something (a closure, primitive, block, etc),
/// determined by how it transforms some input [`Row`] to an output [`Row`].
#[derive(Default, Debug, PartialEq, Eq, Clone)]
pub struct Effect {
    /// Required input stack.
    pub input: Row,
    /// Expected output stack.
    pub output: Row,
}

/// Types of unknowns within the rFST solver.
#[derive(Debug, PartialEq, Eq, Copy, Clone)]
pub enum InferenceVariable {
    /// Type variable.
    Type(TypeVar),
    /// Row variable.
    Row(RowVar),
}

/// An [`Effect`] quantified by [`InferenceVariable`]s with additional
/// [`Constraint`]s.
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct QuantifiedEffect {
    /// Quantified variables i.e. ∀ v₁...vₙ.
    pub variables: Vec<InferenceVariable>,
    /// [`Effect`].
    pub effect: Effect,
    /// [`Constraint`]s that must hold for [`Effect`] to be valid.
    pub constraints: Vec<Constraint>,
}
