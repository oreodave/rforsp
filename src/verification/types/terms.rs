//! The terms in the algebra of rForsp's type system.
//!
//! This algebra is the instrument that permits verification to construct and
//! solve constraint equations on instructions, blocks, and bodies.

use crate::define_id;

define_id!(pub TypeVar);
define_id!(pub RowVar);

impl From<TypeVar> for ValueType {
    fn from(x: TypeVar) -> Self {
        Self::Var(x)
    }
}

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
}

/// Representation of a stack argument ordered from bottom to top.
#[derive(Debug, PartialEq, Eq, Clone)]
pub struct Row {
    /// Possible stack prefix; None represents an exact valued row.
    pub prefix: Option<RowVar>,
    /// Established suffix types, ordered from bottom to top.
    pub suffix: Vec<ValueType>,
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
#[derive(Debug)]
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
}

impl Default for Row {
    fn default() -> Self {
        Self::empty()
    }
}
