//! Runtime variable types and registry.

use crate::{
    define_id,
    helper::Table,
    interner::{Interner, SymId},
    u32_index,
};

define_id!(pub RuntimeVariableId);

/// Type for runtime variable
pub struct RuntimeVariable {
    /// Symbol attached to this runtime variable.
    pub sym: SymId,
    // TODO(oreo)[2026-09-30 04:51]: fields for typing.
}

/// Registry of runtime variables, filled during session initialisation.
pub struct RuntimeVariableRegistry {
    /// Raw vector of variables - indexing derives [`RuntimeVariableId`].
    variables: Table<RuntimeVariableId, RuntimeVariable>,
}

/// Names of default runtime variables within the rForsp language.
pub(super) const VARIABLE_NAMES: [&str; 3] =
    ["*stdout*", "*stdin*", "*stderr*"];

impl RuntimeVariableRegistry {
    /// Construct an empty [`RuntimeVariableRegistry`].
    #[must_use]
    const fn new() -> Self {
        Self {
            variables: Table::new(),
        }
    }

    /// Construct a new [`RuntimeVariableRegistry`] pre-initialised with
    /// expected variables.
    pub fn with_builtins(interner: &mut Interner) -> Self {
        let mut registry = Self::new();
        for name in VARIABLE_NAMES {
            let sym = interner.intern(name);
            let _ = registry.add(sym);
        }
        registry
    }

    /// Add a variable to the registry, returning a [`RuntimeVariableId`] for
    /// the new addition.
    #[must_use]
    fn add(&mut self, sym: SymId) -> RuntimeVariableId {
        // TODO(oreo)[2026-08-17 08:31]: propagate fields required for
        // `RuntimeVariable` to function signature.
        self.variables.push(RuntimeVariable { sym })
    }

    /// Get the associated [`RuntimeVariable`] attached to the given
    /// [`RuntimeVariableId`].
    ///
    /// # Panics
    /// - If given `id` is not valid.
    #[must_use]
    pub fn get(&self, id: RuntimeVariableId) -> &RuntimeVariable {
        self.variables.get(id)
    }

    /// Get the associated [`RuntimeVariable`] attached to the given
    /// [`RuntimeVariableId`], returning `None` if no such [`RuntimeVariable`]
    /// is registered.
    #[must_use]
    pub fn get_opt(&self, id: RuntimeVariableId) -> Option<&RuntimeVariable> {
        self.variables.get_opt(id)
    }

    /// Return an iterator over the [`SymId`] of all variables within the
    /// registry.
    pub fn iter_syms(
        &self,
    ) -> impl ExactSizeIterator<Item = (RuntimeVariableId, SymId)> {
        (0..u32_index(self.variables.len())).map(|i| {
            (
                RuntimeVariableId(i),
                self.variables.get(RuntimeVariableId(i)).sym,
            )
        })
    }
}
