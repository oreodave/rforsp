//! The terms in the algebra of rForsp's type system.
//!
//! This algebra is the instrument that permits verification to construct and
//! solve constraint equations on instructions, blocks, and bodies.

use crate::define_id;

define_id!(pub TypeVar);
define_id!(pub RowVar);

/// Encapsulation of types of values.
///
/// We refer to variants that are not [`ValueType::Var`] as "concrete".
#[derive(Debug, PartialEq, Eq, Clone)]
pub enum ValueType {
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
    /// A sum type between multiple [`ValueType`]s.
    Alternative(Vec<Self>),
    /// A quantified [`Effect`], see [`EffectScheme`].
    EffectScheme(EffectScheme),
}

impl From<TypeVar> for ValueType {
    fn from(x: TypeVar) -> Self {
        Self::Var(x)
    }
}

/// Representation of a stack argument ordered from bottom to top.
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct Row {
    /// Possible stack prefix; None represents an exact valued row.
    pub prefix: Option<RowVar>,
    /// Established suffix types, ordered from bottom to top.
    pub suffix: Vec<ValueType>,
}

impl Row {
    /// A completely empty stack.
    #[must_use]
    pub const fn empty() -> Self {
        Self::closed(Vec::new())
    }

    /// A row with no `prefix` and some `suffix`.
    #[must_use]
    pub const fn closed(suffix: Vec<ValueType>) -> Self {
        Self {
            prefix: None,
            suffix,
        }
    }

    /// A row with some unknown `prefix` [`RowVar`] and defined `suffix`.
    #[must_use]
    pub const fn open(prefix: RowVar, suffix: Vec<ValueType>) -> Self {
        Self {
            prefix: Some(prefix),
            suffix,
        }
    }

    /// An open row with a [`RowVar`] prefix and an empty suffix.
    #[must_use]
    pub const fn singular_prefix(prefix: RowVar) -> Self {
        Self::open(prefix, vec![])
    }

    /// A closed row with a single [`ValueType`] in it suffix.
    #[must_use]
    pub fn singular_suffix(t: ValueType) -> Self {
        Self::closed(vec![t])
    }

    /// Pop a [`ValueType`] from the suffix of a [`Row`].
    #[must_use]
    pub fn pop(&mut self) -> Option<ValueType> {
        self.suffix.pop()
    }
}

impl Default for Row {
    fn default() -> Self {
        Self::empty()
    }
}

/// The effect of executing something (a closure, primitive, block, etc),
/// determined by how it transforms some input [`Row`] to an output [`Row`].
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct Effect {
    /// Required input stack.
    pub input: Row,
    /// Expected output stack.
    pub output: Row,
}

/// Constraint equations on terms within the type system.
#[derive(Debug, Eq, Clone)]
pub enum Constraint {
    /// Equivalence between two [`Row`]s.
    RowEq(Row, Row),
    /// Equivalence between two [`ValueType`]s.
    TypeEq(ValueType, ValueType),
    /// Calling the given [`ValueType`] has the given [`Effect`].
    CallEffect(ValueType, Effect),
    /// A deferred joining of two rows.
    Join {
        /// left [`Row`]
        left: Row,
        /// right [`Row`]
        right: Row,
        /// result of joining `left` and `right`.
        result: Row,
    },
}

impl PartialEq for Constraint {
    fn eq(&self, other: &Self) -> bool {
        match (self, other) {
            // We need reflexivity on `RowEq` and `TypeEq`.
            (Self::RowEq(a_1, a_2), Self::RowEq(b_1, b_2)) => {
                (a_1 == b_1 && a_2 == b_2) || (a_1 == b_2 && a_2 == b_1)
            }
            (Self::TypeEq(a_1, a_2), Self::TypeEq(b_1, b_2)) => {
                (a_1 == b_1 && a_2 == b_2) || (a_1 == b_2 && a_2 == b_1)
            }
            // All the rest are structural.
            (Self::CallEffect(t_1, e_1), Self::CallEffect(t_2, e_2)) => {
                t_1 == t_2 && e_1 == e_2
            }
            (
                Self::Join {
                    left: l_1,
                    right: r_1,
                    result: eq_1,
                },
                Self::Join {
                    left: l_2,
                    right: r_2,
                    result: eq_2,
                },
            ) => l_1 == l_2 && r_1 == r_2 && eq_1 == eq_2,
            _ => false,
        }
    }
}

/// Types of unknowns within the rFST solver.
#[derive(Debug, PartialEq, Eq, Copy, Clone)]
pub enum InferenceVariable {
    /// Type variable.
    Type(TypeVar),
    /// Row variable.
    Row(RowVar),
}

/// An [`Effect`] quantified by [`InferenceVariable`]s.
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct EffectScheme {
    /// Quantified variables i.e. ∀ v₁...vₙ.
    pub variables: Vec<InferenceVariable>,
    /// The call effect: ρ → σ.
    pub effect: Effect,
    /// [`Constraint`]s that the effect is subject to, may involve the
    /// `variables`.
    pub constraints: Vec<Constraint>,
}
