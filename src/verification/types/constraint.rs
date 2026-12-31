//! Constraints are equations within rFST, introduced during the solving
//! process.

use crate::verification::types::{Effect, Row, Term};

/// Constraint equations on terms within the type system.
#[derive(Debug, Eq, Clone)]
pub enum Constraint {
    /// Equivalence between two [`Row`]s.
    RowEq(Row, Row),
    /// Equivalence between two [`Term`]s.
    TypeEq(Term, Term),
    /// Calling the given [`Term`] has the given [`Effect`].
    CallEffect(Term, Effect),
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
