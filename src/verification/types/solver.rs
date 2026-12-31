//! [`Constraint`] solver - given a [`Context`], solve the [`Constraint`]s
//! within it, mutating the bindings within it.

use crate::verification::types::{Constraint, Context};

/// Solve the [`Constraint`]s within the given [`Context`].
pub fn solve(ctx: &mut Context) {
    while let Some(eqn) = ctx.constraints.pop() {
        match eqn {
            Constraint::RowEq(r1, r2) => {
                todo!("Row equality");
            }
            Constraint::TypeEq(t1, t2) => {
                todo!("Type equality");
            }
            Constraint::CallEffect(t, e) => {
                todo!("Call Effect solving");
            }
            Constraint::Join {
                left,
                right,
                result,
            } => {
                todo!("Row joins");
            }
        }
    }
}
