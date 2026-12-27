//! Primitive type and registry.

use crate::{
    define_id,
    helper::Table,
    interner::{Interner, SymId},
    u32_index,
};

define_id!(pub PrimitiveId);

/// Type for primitive
pub struct Primitive {
    /// Symbol attached to this primitive.
    pub sym: SymId,
    // TODO(oreo)[2026-08-17 08:26]: fields for stack signature, heap effect,
    // runtime impl, and lowering.
}

/// Registry of [`Primitive`]s.
pub type PrimitiveRegistry = Table<PrimitiveId, Primitive>;

/// Names of default primitives within the rForsp language.  NOTE: ordering is
/// important for the [`with_builtins`] method.
pub(super) const PRIMITIVE_NAMES: [&str; 27] = [
    "cons", "car", "cdr", "eq", "cswap", "tag", "read", "write", "exit", "+",
    "-", "*", "/", "&", "|", "~&", "<<", ">>", "rec", "if", "copy", "length",
    "vmake", "vpush", "vpop", "vget", "vset",
];

/// Generate a [`PrimitiveRegistry`] with the default built-in primitives.
pub fn with_builtins(interner: &mut Interner) -> PrimitiveRegistry {
    let mut registry = PrimitiveRegistry::new();
    for name in PRIMITIVE_NAMES {
        let sym = interner.intern(name);
        let _ = registry.push(Primitive { sym });
    }
    registry
}
