//! Rows are representations of the stack within rFST.

use crate::{define_id, verification::types::Term};

define_id!(pub RowVar);

/// Representation of a stack argument ordered from bottom to top.
#[derive(Default, Debug, PartialEq, Eq, Clone)]
pub struct Row {
    /// Possible stack prefix; None represents an exact valued row.
    pub prefix: Option<RowVar>,
    /// Established suffix types, ordered from bottom to top.
    pub suffix: Vec<Term>,
}

impl Row {
    /// A completely empty stack.
    #[must_use]
    pub const fn empty() -> Self {
        Self::closed(Vec::new())
    }

    /// A row with no `prefix` and some `suffix`.
    #[must_use]
    pub const fn closed(suffix: Vec<Term>) -> Self {
        Self {
            prefix: None,
            suffix,
        }
    }

    /// A row with some unknown `prefix` [`RowVar`] and defined `suffix`.
    #[must_use]
    pub const fn open(prefix: RowVar, suffix: Vec<Term>) -> Self {
        Self {
            prefix: Some(prefix),
            suffix,
        }
    }

    /// An open row with a [`RowVar`] prefix and an empty suffix.
    #[must_use]
    pub const fn singular_prefix(prefix: RowVar) -> Self {
        Self::open(prefix, Vec::new())
    }

    /// A closed row with a single [`Term`] in its suffix.
    #[must_use]
    pub fn singular_suffix(t: Term) -> Self {
        Self::closed(vec![t])
    }

    /// Push a [`Term`] into the suffix of this [`Row`].
    pub fn push(&mut self, v: Term) {
        self.suffix.push(v);
    }

    /// Pop a [`Term`] from the suffix of a [`Row`].
    #[must_use]
    pub fn pop(&mut self) -> Option<Term> {
        self.suffix.pop()
    }
}
