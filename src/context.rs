//! Compilation context.

use crate::{interner::Interner, runtime, source::SourceTable};

/// Compilation Context.
///
/// Holds only state that must outlive a single phase.
/// [`Diagnostics`][crate::diagnostics::Diagnostics] are deliberately absent
/// since each phase accumulates its own and the driver gates on them.
pub struct Compilation {
    /// [`SourceTable`] for the current context.
    pub table: SourceTable,
    /// [`Interner`] for the current context.
    pub interner: Interner,
    /// [`runtime::PrimitiveRegistry`] for the current context.
    pub primitives: runtime::PrimitiveRegistry,
    /// [`runtime::VariableRegistry`] for the current context.
    pub variables: runtime::VariableRegistry,
}

impl Compilation {
    /// Construct a new Compilation Context.
    #[must_use]
    pub fn new() -> Self {
        let mut interner = Interner::new();
        let primitives = runtime::primitives::with_builtins(&mut interner);
        let variables = runtime::variables::with_builtins(&mut interner);

        Self {
            table: SourceTable::new(),
            interner,
            primitives,
            variables,
        }
    }
}

impl Default for Compilation {
    fn default() -> Self {
        Self::new()
    }
}
