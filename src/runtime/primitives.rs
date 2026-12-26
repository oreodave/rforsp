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

/// Registry of primitives, filled in during session initialisation.
pub struct PrimitiveRegistry {
    /// Raw vector of primitives from which [`PrimitiveId`] is derived.
    primitives: Table<PrimitiveId, Primitive>,
}

/// Names of default primitives within the rForsp language.
/// NOTE: ordering is important for the [`PrimitiveRegistry::with_builtins`]
/// method.
pub(super) const PRIMITIVE_NAMES: [&str; 27] = [
    "cons", "car", "cdr", "eq", "cswap", "tag", "read", "write", "exit", "+",
    "-", "*", "/", "&", "|", "~&", "<<", ">>", "rec", "if", "copy", "length",
    "vmake", "vpush", "vpop", "vget", "vset",
];

impl PrimitiveRegistry {
    /// Construct a new [`PrimitiveRegistry`].
    #[must_use]
    const fn new() -> Self {
        Self {
            primitives: Table::new(),
        }
    }

    /// Construct a new [`PrimitiveRegistry`] pre-initialised with expected
    /// primitives.
    pub fn with_builtins(interner: &mut Interner) -> Self {
        let mut registry = Self::new();
        for name in PRIMITIVE_NAMES {
            let sym = interner.intern(name);
            let _ = registry.add(sym);
        }
        registry
    }

    /// Add a primitive to the registry, returning a [`PrimitiveId`] for the new
    /// addition.
    #[must_use]
    fn add(&mut self, sym: SymId) -> PrimitiveId {
        // TODO(oreo)[2026-08-17 08:31]: propagate fields required for
        // `Primitive` to function signature.
        self.primitives.push(Primitive { sym })
    }

    /// Get the associated [`Primitive`] attached to the given [`PrimitiveId`].
    ///
    /// # Panics
    /// - If given `id` is not valid.
    #[must_use]
    pub fn get(&self, id: PrimitiveId) -> &Primitive {
        self.primitives.get(id)
    }

    /// Get the associated [`Primitive`] attached to the given [`PrimitiveId`],
    /// returning `None` if no such [`Primitive`] is registered.
    #[must_use]
    pub fn get_opt(&self, id: PrimitiveId) -> Option<&Primitive> {
        self.primitives.get_opt(id)
    }

    /// Return an iterator over the [`SymId`] of all primitives within the
    /// registry.
    pub fn iter_syms(
        &self,
    ) -> impl ExactSizeIterator<Item = (PrimitiveId, SymId)> {
        (0..u32_index(self.primitives.len()))
            .map(|i| (PrimitiveId(i), self.primitives.get(PrimitiveId(i)).sym))
    }
}
