//! Runtime variable types and registry.

use crate::{
    define_id,
    helper::Table,
    interner::{Interner, SymId},
    u32_index,
};

define_id!(pub VariableId);

/// Type for runtime variable
pub struct Variable {
    /// Symbol attached to this runtime variable.
    pub sym: SymId,
    // TODO(oreo)[2026-09-30 04:51]: fields for typing.
}

/// Registry of runtime variables, filled during session initialisation.
pub type VariableRegistry = Table<VariableId, Variable>;

/// Names of default runtime variables within the rForsp language.
pub(super) const VARIABLE_NAMES: [&str; 3] =
    ["*stdout*", "*stdin*", "*stderr*"];

/// Construct a new [`VariableRegistry`] pre-initialised with
/// expected variables.
pub fn with_builtins(interner: &mut Interner) -> VariableRegistry {
    let mut registry = VariableRegistry::new();
    for name in VARIABLE_NAMES {
        let sym = interner.intern(name);
        let _ = registry.push(Variable { sym });
    }
    registry
}
