//! Structural checkers to ensure the given [`Module`] of SIR is valid to
//! traverse.
//!
//! This process produces a [`CheckedModule`] which is guaranteed to have been
//! structurally verified.

use std::collections::HashSet;

use crate::{
    diagnostics::Diagnostics,
    runtime::{PrimitiveRegistry, RuntimeVariableRegistry},
    sir::{BlockId, Body, BodyId, Instruction, Module, Target, TerminatorKind},
    source::{SourceTable, SyntaxId},
    verification::structural::error::{StructuralError, StructuralErrorKind},
};

/// Observed [`BlockId`]'s within [`BodyId`]s while traversing from the entry
/// body/block.
pub type ObservedBlocks = HashSet<(BodyId, BlockId)>;

/// Result of structural checking.
pub struct CheckedModule<'a> {
    /// Module that has been structurally verified.
    pub module: &'a Module,
    /// [`ObservedBlocks`].
    pub seen: ObservedBlocks,
}

/// Perform a structural check on the given [`Module`] using the compilation
/// context ([`SourceTable`], [`PrimitiveRegistry`],
/// [`RuntimeVariableRegistry`]).
///
/// Returns a [`CheckedModule`] if checking was successful.
#[must_use]
pub fn check<'a>(
    module: &'a Module,
    source_table: &'a SourceTable,
    primitives: &'a PrimitiveRegistry,
    variables: &'a RuntimeVariableRegistry,
) -> (Option<CheckedModule<'a>>, Diagnostics) {
    StructuralChecker::new(module, source_table, primitives, variables)
        .traverse()
}

/// State for structural checking.
struct StructuralChecker<'t> {
    /// Primitive registry.
    primitives: &'t PrimitiveRegistry,
    /// Variable registry.
    variables: &'t RuntimeVariableRegistry,
    /// Source table used to validate SIR origins.
    sources: &'t SourceTable,
    /// Module being checked.
    module: &'t Module,
    /// Work stack.
    stack: Vec<Work>,
    /// [`ObservedBlocks`].
    seen: ObservedBlocks,
    /// Diagnostics arisen during checking.
    diagnostics: Diagnostics,
}

impl<'t> StructuralChecker<'t> {
    /// Construct a new [`StructuralChecker`].
    fn new(
        module: &'t Module,
        sources: &'t SourceTable,
        primitives: &'t PrimitiveRegistry,
        variables: &'t RuntimeVariableRegistry,
    ) -> Self {
        Self {
            module,
            sources,
            primitives,
            variables,
            stack: vec![Work::default()],
            seen: ObservedBlocks::new(),
            diagnostics: Diagnostics::new(),
        }
    }

    /// Completely traverse the [`Module`], returning Some([`CheckedModule`])
    /// if successful.
    fn traverse(mut self) -> (Option<CheckedModule<'t>>, Diagnostics) {
        while let Some(Work {
            origin,
            body: body_id,
            block: block_id,
        }) = self.stack.pop()
        {
            let Some(body) = self.module.bodies.get_opt(body_id) else {
                self.report(
                    StructuralErrorKind::Body { body: body_id },
                    origin,
                );
                continue;
            };
            let Some(block) = body.blocks.get_opt(block_id) else {
                self.report(
                    StructuralErrorKind::Block {
                        body: body_id,
                        block: block_id,
                    },
                    origin,
                );
                continue;
            };

            if !self.seen.insert((body_id, block_id)) {
                continue;
            }

            let terminator_origin = block.terminator.origin.filter(|&origin| {
                if origin.index() < self.sources.origin_count() {
                    return true;
                }
                self.report(
                    StructuralErrorKind::InvalidOrigin {
                        origin,
                        body: body_id,
                        block: block_id,
                    },
                    None,
                );
                false
            });

            // Before the instructions, deal with the terminator.
            match block.terminator.kind {
                // Nothing more to add.
                TerminatorKind::End => {}
                // Push just the jumped block.
                TerminatorKind::Jump(other) => self.stack.push(Work {
                    body: body_id,
                    block: other,
                    origin: terminator_origin,
                }),
                // Branches require both blocks on the stack.
                TerminatorKind::Branch {
                    then_block,
                    else_block,
                } => self.stack.extend([
                    Work {
                        body: body_id,
                        block: else_block,
                        origin: terminator_origin,
                    },
                    Work {
                        body: body_id,
                        block: then_block,
                        origin: terminator_origin,
                    },
                ]),
            }

            if block.instructions.len() != block.origins.len() {
                self.report(
                    StructuralErrorKind::OriginCount {
                        body: body_id,
                        block: block_id,
                        instructions: block.instructions.len(),
                        origins: block.origins.len(),
                    },
                    origin,
                );
            }
            for (inst, &origin) in
                block.instructions.iter().zip(block.origins.iter())
            {
                if origin.index() >= self.sources.origin_count() {
                    self.report(
                        StructuralErrorKind::InvalidOrigin {
                            origin,
                            body: body_id,
                            block: block_id,
                        },
                        None,
                    );
                    continue;
                }
                self.check_instruction(inst, origin, body_id, body);
            }
        }

        (
            (!self.diagnostics.has_errors()).then_some(CheckedModule {
                module: self.module,
                seen: self.seen,
            }),
            self.diagnostics,
        )
    }

    /// Validate a single instruction, potentially creating more [`Work`].
    fn check_instruction(
        &mut self,
        inst: &Instruction,
        origin: SyntaxId,
        body_id: BodyId,
        body: &Body,
    ) {
        let valid_local = |l| body.locals.valid_id(l);
        let valid_capture = |c| body.captures.get_opt(c).is_some();
        match inst {
            &Instruction::PushData(d) => {
                if self.module.data.get_opt(d).is_none() {
                    self.report(
                        StructuralErrorKind::Datum { datum: d },
                        Some(origin),
                    );
                }
            }

            &Instruction::Bind(l) => {
                if !valid_local(l) {
                    self.report(
                        StructuralErrorKind::Local {
                            body: body_id,
                            local: l,
                        },
                        Some(origin),
                    );
                }
            }

            &Instruction::Load(t) | &Instruction::Call(t) => match t {
                Target::Local(l) => {
                    if !valid_local(l) {
                        self.report(
                            StructuralErrorKind::Local {
                                body: body_id,
                                local: l,
                            },
                            Some(origin),
                        );
                    }
                }
                Target::Captured(c) => {
                    if !valid_capture(c) {
                        self.report(
                            StructuralErrorKind::Capture {
                                body: body_id,
                                capture: c,
                            },
                            Some(origin),
                        );
                    }
                }
                Target::Primitive(p) => {
                    if self.primitives.get_opt(p).is_none() {
                        self.report(
                            StructuralErrorKind::Primitive { primitive: p },
                            Some(origin),
                        );
                    }
                }

                Target::Variable(v) => {
                    if self.variables.get_opt(v).is_none() {
                        self.report(
                            StructuralErrorKind::RuntimeVariable {
                                variable: v,
                            },
                            Some(origin),
                        );
                    }
                }
            },

            // A closure requires further work.
            &Instruction::MakeClosure(body, _) => {
                self.stack.push(Work {
                    body,
                    block: BlockId::default(),
                    origin: Some(origin),
                });
            }
        }
    }

    /// Record a failure at the caller with an optional checked syntax origin.
    #[track_caller]
    fn report(&mut self, kind: StructuralErrorKind, origin: Option<SyntaxId>) {
        self.diagnostics
            .push(StructuralError::new(kind, origin).into());
    }
}

/// Further traversal payloads
#[derive(Debug, Default)]
struct Work {
    /// Origin of this [`Work`].
    origin: Option<SyntaxId>,
    /// [`BodyId`].
    body: BodyId,
    /// [`BlockId`].
    block: BlockId,
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::{
        helper::Id,
        interner::Interner,
        runtime::{PrimitiveRegistry, RuntimeVariableRegistry},
        sir::{DatumId, Instruction},
        source::SourceTable,
    };

    fn checker_inputs() -> (
        Module,
        SourceTable,
        PrimitiveRegistry,
        RuntimeVariableRegistry,
    ) {
        let module = Module::new();
        let sources = SourceTable::new();
        let mut interner = Interner::new();
        let primitives = PrimitiveRegistry::with_builtins(&mut interner);
        let variables = RuntimeVariableRegistry::with_builtins(&mut interner);
        (module, sources, primitives, variables)
    }

    #[test]
    fn invalid_instruction_origin_fails_traversal() {
        let (mut module, sources, primitives, variables) = checker_inputs();
        let datum = module.data.push(crate::sir::Datum::Int(0));
        let body = module.get_entry_mut();
        body.blocks.get_mut(BlockId::default()).push_instruction(
            Instruction::PushData(datum),
            SyntaxId::from_index(99),
        );
        let (observed, diagnostics) =
            StructuralChecker::new(&module, &sources, &primitives, &variables)
                .traverse();
        assert!(observed.is_none());
        assert_eq!(diagnostics.error_count(), 1);
        assert!(
            diagnostics.items()[0]
                .message
                .contains("invalid syntax origin")
        );
        assert_eq!(diagnostics.items()[0].site, crate::diagnostics::Site::None);
    }

    #[test]
    fn invalid_terminator_origin_fails_traversal() {
        let (mut module, sources, primitives, variables) = checker_inputs();
        let invalid = SyntaxId::from_index(99);
        let block = module.get_entry_mut().blocks.get_mut(BlockId::default());
        block.terminator.origin = Some(invalid);
        block.terminator.kind = TerminatorKind::Jump(BlockId::from_index(1));
        let (observed, diagnostics) =
            StructuralChecker::new(&module, &sources, &primitives, &variables)
                .traverse();
        assert!(observed.is_none());
        assert_eq!(diagnostics.error_count(), 2); // invalid origin and missing destination block
        assert!(
            diagnostics.items()[0]
                .message
                .contains("invalid syntax origin")
        );
        assert!(diagnostics.items().iter().all(|diagnostic| {
            diagnostic.site == crate::diagnostics::Site::None
        }));
    }

    #[test]
    fn missing_jump_target_uses_valid_terminator_origin() {
        let (mut module, mut sources, primitives, variables) = checker_inputs();
        let source = sources
            .add_source_raw("t", "x".into())
            .expect("valid source");
        let origin = sources.add_origin(source, crate::source::Span::new(0, 1));
        let block = module.get_entry_mut().blocks.get_mut(BlockId::default());
        block.terminator.origin = Some(origin);
        block.terminator.kind = TerminatorKind::Jump(BlockId::from_index(1));

        let (observed, diagnostics) =
            StructuralChecker::new(&module, &sources, &primitives, &variables)
                .traverse();
        assert!(observed.is_none());
        assert_eq!(diagnostics.error_count(), 1);
        assert_eq!(
            diagnostics.items()[0].site,
            crate::diagnostics::Site::Syntax(origin)
        );
    }
    #[test]
    fn mismatched_instruction_origins_report_body_and_block() {
        let (mut module, sources, primitives, variables) = checker_inputs();
        module
            .get_entry_mut()
            .blocks
            .get_mut(BlockId::default())
            .instructions
            .push(Instruction::PushData(DatumId::default()));
        let (observed, diagnostics) =
            StructuralChecker::new(&module, &sources, &primitives, &variables)
                .traverse();
        assert!(observed.is_none());
        assert!(diagnostics.items()[0].message.contains("BodyId(0)"));
        assert!(diagnostics.items()[0].message.contains("BlockId(0)"));
    }
}
