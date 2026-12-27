//! Generalised drivers for each phase of the compiler.
//!
//! Each driver attempts every source, accumulates the diagnostics together,
//! and gates once at the phase boundary.

use crate::{
    context::Compilation,
    diagnostics::{Aborted, Class, Diagnostics, Phase, Site, conv::ice},
    lexer::{Token, tokenise},
    log::{Log, log_hir, log_sir, log_tokens},
    lowering::lower,
    parser::{HirForm, parse},
    sir::Module,
    source::SourceId,
    verification::structural::{CheckedModule, check},
};

/// Types of source inputs for compilation.
pub enum SourceInput {
    /// File with a filename
    File(String),
    /// Embedded content.
    Embedded {
        /// Internal name of source.
        name: &'static str,
        /// Contents of source.
        contents: &'static str,
    },
}

/// Compile a set of `inputs`.
///
/// # Errors
/// - If a compilation phase fails
pub fn compile(
    inputs: &[SourceInput],
    ctx: &mut Compilation,
    diagnostics: &mut Diagnostics,
    log: Log,
    log_out: &mut impl std::fmt::Write,
) -> Result<(), Aborted> {
    // TODO(oreo)[2026-10-12 20:09:59]: Wire in verification.
    let sources = sources_from_inputs(inputs, diagnostics, ctx)?;

    let lexes = lex_sources(&sources, diagnostics, ctx)?;
    let _ = log_tokens(&sources, &lexes, log, ctx, log_out);

    let body = parse_streams(&sources, &lexes, diagnostics, ctx)?;
    let _ = log_hir(&lexes, &body, log, ctx, log_out);

    let module = lower_forms(&body, diagnostics, ctx)?;
    let _ = log_sir(&body, &module, log, ctx, log_out);

    let checked_module = structural_check(&module, diagnostics, ctx)?;

    Ok(())
}

/// Pass a phase's results through only if that phase reported no errors.
///
/// The merge is unconditional.  The decision reads the phase's own
/// [`Diagnostics`] so errors from an earlier phase do not gate this one.
fn gate<T>(
    global_diags: &mut Diagnostics,
    local_diags: Diagnostics,
    container: T,
    phase: Phase,
) -> Result<T, Aborted> {
    let ret = (!local_diags.has_errors())
        .then_some(container)
        .ok_or_else(|| Aborted::new(phase));
    global_diags.merge(local_diags);
    ret
}

/// Add a set of inputs to the given [`SourceTable`][crate::source::SourceTable].
///
/// # Errors
/// - If any error [`Diagnostic`][crate::diagnostics::Diagnostic]s are created
///   while adding inputs to the table.
fn sources_from_inputs(
    inputs: &[SourceInput],
    diagnostics: &mut Diagnostics,
    ctx: &mut Compilation,
) -> Result<Vec<SourceId>, Aborted> {
    let mut local = Diagnostics::new();
    let mut sources = Vec::new();

    for input in inputs {
        let result = match input {
            SourceInput::File(filename) => ctx.table.add_source_file(filename),
            SourceInput::Embedded { name, contents } => {
                ctx.table.add_source_raw(name, contents.to_string())
            }
        };

        match result {
            Ok(id) => sources.push(id),
            Err(e) => local.push(e.into()),
        }
    }

    gate(diagnostics, local, sources, Phase::Source)
}

/// Lex a sequence of [`SourceId`] into Token Streams.
///
/// # Errors
/// - If any error [`Diagnostic`][crate::diagnostics::Diagnostic]s are created
///   while lexing the given sources.
fn lex_sources(
    source_ids: &[SourceId],
    diagnostics: &mut Diagnostics,
    ctx: &Compilation,
) -> Result<Vec<Vec<Token>>, Aborted> {
    let mut local = Diagnostics::new();
    let mut token_sets = Vec::new();

    for &id in source_ids {
        let (tokens, mut lexer_diags) = tokenise(id, &ctx.table);

        match tokens {
            Some(token_set) => token_sets.push(token_set),
            None => {
                // `tokenise` withholds its tokens only when it reported.  No
                // tokens and no errors means the phase dropped its output.
                if !lexer_diags.has_errors() {
                    lexer_diags.push(ice(
                        Class::ICEDroppedOutput,
                        Site::Source(id),
                        "lexing produced no tokens",
                    ));
                }
            }
        }

        local.merge(lexer_diags);
    }

    gate(diagnostics, local, token_sets, Phase::Lex)
}

/// Parse a collection of [`Token`] streams, merging their results all together
/// into one sequence of [`HirForm`].
///
/// The merged sequence is in the order of the [`Token`] streams given.
///
/// # Errors
/// - If any error [`Diagnostic`][crate::diagnostics::Diagnostic]s are created
///   while parsing the given [`Token`] streams.
fn parse_streams(
    source_ids: &[SourceId],
    token_streams: &[Vec<Token>],
    diagnostics: &mut Diagnostics,
    ctx: &mut Compilation,
) -> Result<Vec<HirForm>, Aborted> {
    debug_assert_eq!(
        source_ids.len(),
        token_streams.len(),
        "Expected source_ids and token_streams to be paired."
    );

    let mut local = Diagnostics::new();
    let mut body = Vec::new();

    for (&source_id, token_stream) in
        source_ids.iter().zip(token_streams.iter())
    {
        let (forms, mut parse_diags) =
            parse(token_stream, source_id, &mut ctx.table, &mut ctx.interner);

        let Some(forms) = forms else {
            // Parser has witheld forms - probably because of some parsing
            // error.  We should go onto the next token stream.

            // However, if there isn't an error then we've violated a compiler
            // invariant - so report it.
            if !parse_diags.has_errors() {
                parse_diags.push(ice(
                    Class::ICEDroppedOutput,
                    Site::Source(source_id),
                    "parsing produced no forms",
                ));
            }

            local.merge(parse_diags);
            continue;
        };

        // A debug level test to check the following invariant: the
        // number of tokens that AREN'T a closing token is exactly with
        // the number of forms parsed.
        #[cfg(debug_assertions)]
        {
            let expected = token_stream
                .iter()
                .filter(|t| {
                    !matches!(
                        t.kind,
                        crate::lexer::TokenKind::VecEnd
                            | crate::lexer::TokenKind::ListEnd
                    )
                })
                .count();
            let mut got = 0usize;
            crate::parser::dfs(&forms, |_, _| got += 1);

            if got != expected {
                parse_diags.push(ice(
                    Class::ICEDroppedOutput,
                    Site::Source(source_id),
                    format!(
                        "parsed {got} forms from {expected} non-closing tokens"
                    ),
                ));
            }
        }

        body.extend(forms);
        local.merge(parse_diags);
    }

    gate(diagnostics, local, body, Phase::Parse)
}

/// Lower a sequence of [`HirForm`]s into a [`Module`] in the Stack-based
/// Intermediate Language.
///
/// # Errors
/// - If any error [`Diagnostic`][crate::diagnostics::Diagnostic]s are created
///   while lowering the given [`HirForm`]s.
fn lower_forms(
    forms: &[HirForm],
    diagnostics: &mut Diagnostics,
    ctx: &Compilation,
) -> Result<Module, Aborted> {
    let (module, mut local) = lower(forms, &ctx.primitives, &ctx.variables);
    if module.is_none() && !local.has_errors() {
        local.push(ice(
            Class::ICEDroppedOutput,
            Site::None,
            "lowering with-held Module but has no errors",
        ));
    }

    gate(diagnostics, local, module, Phase::Lowering)?
        .ok_or_else(|| Aborted::new(Phase::Lowering))
}

/// Structurally verify an SIR [`Module`], returning a [`CheckedModule`] if
/// successful.
fn structural_check<'a>(
    module: &'a Module,
    diagnostics: &mut Diagnostics,
    ctx: &'a Compilation,
) -> Result<CheckedModule<'a>, Aborted> {
    let (module, mut local) =
        check(module, &ctx.table, &ctx.primitives, &ctx.variables);
    if module.is_none() && !local.has_errors() {
        local.push(ice(
            Class::ICEDroppedOutput,
            Site::None,
            "structural checking with-held CheckedModule but has no errors",
        ));
    }

    gate(diagnostics, local, module, Phase::Structural)?
        .ok_or_else(|| Aborted::new(Phase::Structural))
}

#[cfg(test)]
#[expect(clippy::panic, reason = "test failures report unexpected IR shapes")]
mod tests {
    use crate::{
        diagnostics::Diagnostic,
        parser::HirKind,
        sir::{BlockId, Instruction, Target},
        source::Span,
    };

    use super::*;

    /// An error diagnostic with no location.
    fn err(message: &str) -> Diagnostic {
        Diagnostic::new(Class::SourceReadError, Site::None, message)
    }

    /// An accumulator holding one error.
    fn dirty(message: &str) -> Diagnostics {
        let mut d = Diagnostics::new();
        d.push(err(message));
        d
    }

    #[test]
    fn gate_polarity() {
        // Any diagnostic in the local accumulator gates.
        let mut global = Diagnostics::new();
        assert_eq!(gate(&mut global, Diagnostics::new(), 7, Phase::Lex), Ok(7));
        assert_eq!(
            gate(&mut global, dirty("a"), 7, Phase::Lex),
            Err(Aborted::new(Phase::Lex))
        );
    }

    #[test]
    fn gate_merges() {
        // The merge happens even when the caller already holds an error.
        let mut global = Diagnostics::new();
        let mut clean = Diagnostics::new();
        clean.push(err("a"));

        assert!(gate(&mut global, clean, (), Phase::Source).is_err());
        assert!(gate(&mut global, dirty("b"), (), Phase::Lex).is_err());

        let msgs: Vec<&str> =
            global.items().iter().map(|d| d.message.as_str()).collect();
        assert_eq!(msgs, ["a", "b"]);
        assert_eq!(global.error_count(), 2);
    }

    #[test]
    fn gate_ignores_earlier_errors() {
        // An earlier phase's errors do not gate this one.  That phase gated
        // on them already.
        let mut global = dirty("earlier phase");
        assert_eq!(gate(&mut global, Diagnostics::new(), 7, Phase::Lex), Ok(7));
    }

    #[test]
    fn sources_attempt_all_inputs() {
        let mut ctx = Compilation::new();
        let mut diags = Diagnostics::new();
        let files = ["/nonexistent/a".to_owned(), "/nonexistent/b".to_owned()]
            .map(SourceInput::File);

        assert_eq!(
            sources_from_inputs(&files, &mut diags, &mut ctx,),
            Err(Aborted::new(Phase::Source))
        );
        assert_eq!(
            diags.error_count(),
            2,
            "one missing file cannot hide another"
        );
    }

    #[test]
    fn lex_gates_per_source() {
        let mut ctx = Compilation::new();
        let good = ctx
            .table
            .add_source_raw("good", "1 2 add".to_owned())
            .expect("raw source");
        let bad = ctx
            .table
            .add_source_raw("bad", "^ $".to_owned())
            .expect("raw source");

        // A clean source's tokens are discarded because a sibling failed.
        let mut diags = Diagnostics::new();
        assert_eq!(
            lex_sources(&[good, bad], &mut diags, &ctx,),
            Err(Aborted::new(Phase::Lex))
        );
        assert_eq!(diags.error_count(), 2);

        let mut diags = Diagnostics::new();
        let tokens = lex_sources(&[good], &mut diags, &ctx)
            .expect("a clean source passes");
        assert_eq!(tokens[0].len(), 3);
        assert!(!diags.has_errors());
    }

    #[test]
    fn lower_forms_returns_a_module_with_shared_lexical_targets() {
        let mut ctx = Compilation::new();
        let source = ctx
            .table
            .add_source_raw("lowering", "1 $x ^x x".to_owned())
            .expect("raw source");
        let x = ctx.interner.intern("x");
        let origins = [
            Span::new(0, 1),
            Span::new(2, 4),
            Span::new(5, 7),
            Span::new(8, 9),
        ]
        .map(|span| ctx.table.add_origin(source, span));
        let forms = [
            HirForm::new(origins[0], HirKind::Int(1)),
            HirForm::new(origins[1], HirKind::Bind(x)),
            HirForm::new(origins[2], HirKind::Load(x)),
            HirForm::new(origins[3], HirKind::Call(x)),
        ];
        let mut diagnostics = Diagnostics::new();

        let module = lower_forms(&forms, &mut diagnostics, &ctx)
            .expect("lexical references lower through the driver");
        assert!(!diagnostics.has_errors());
        let block = module.get_entry().blocks.get(BlockId::default());
        assert_eq!(block.origins, origins);
        let local = match block.instructions[1] {
            Instruction::Bind(local) => local,
            ref other => panic!("expected bind, got {other:?}"),
        };
        assert!(matches!(
            block.instructions[2],
            Instruction::Load(Target::Local(found)) if found == local
        ));
        assert!(matches!(
            block.instructions[3],
            Instruction::Call(Target::Local(found)) if found == local
        ));
    }

    #[test]
    fn lower_forms_merges_errors_and_aborts_in_lowering_phase() {
        let mut ctx = Compilation::new();
        let source = ctx
            .table
            .add_source_raw("lowering", "^missing missing".to_owned())
            .expect("raw source");
        let missing = ctx.interner.intern("missing");
        let origins = [Span::new(0, 8), Span::new(9, 16)]
            .map(|span| ctx.table.add_origin(source, span));
        let forms = [
            HirForm::new(origins[0], HirKind::Load(missing)),
            HirForm::new(origins[1], HirKind::Call(missing)),
        ];
        let mut diagnostics = Diagnostics::new();

        assert!(matches!(
            lower_forms(&forms, &mut diagnostics, &ctx),
            Err(phase) if phase == Aborted::new(Phase::Lowering)
        ));
        assert_eq!(diagnostics.error_count(), 2);
        for (diagnostic, origin) in diagnostics.items().iter().zip(origins) {
            assert_eq!(diagnostic.class, Class::LoweringUnresolvedSymbol);
            assert_eq!(diagnostic.site, Site::Syntax(origin));
        }
    }

    #[test]
    fn compile_lowers_one_lexical_program_across_sources() {
        let mut ctx = Compilation::new();
        let mut diagnostics = Diagnostics::new();
        let mut output = String::new();
        let inputs = [
            SourceInput::Embedded {
                name: "declaration",
                contents: "1 $x",
            },
            SourceInput::Embedded {
                name: "use",
                contents: "^x x",
            },
        ];

        assert_eq!(
            compile(
                &inputs,
                &mut ctx,
                &mut diagnostics,
                Log::NONE,
                &mut output
            ),
            Ok(())
        );
        assert!(diagnostics.items().is_empty());
        assert_eq!(output, "");
    }

    #[test]
    fn compile_reports_lowering_errors_from_multiple_sources() {
        let mut ctx = Compilation::new();
        let mut diagnostics = Diagnostics::new();
        let mut output = String::new();
        let inputs = [
            SourceInput::Embedded {
                name: "first",
                contents: "^missing",
            },
            SourceInput::Embedded {
                name: "second",
                contents: "missing",
            },
        ];

        assert_eq!(
            compile(
                &inputs,
                &mut ctx,
                &mut diagnostics,
                Log::NONE,
                &mut output
            ),
            Err(Aborted::new(Phase::Lowering))
        );
        assert_eq!(diagnostics.error_count(), 2);
        for (item, name) in diagnostics.items().iter().zip(["first", "second"])
        {
            assert_eq!(item.class, Class::LoweringUnresolvedSymbol);
            let Site::Syntax(id) = item.site else {
                panic!(
                    "expected syntax-backed diagnostic, got {:?}",
                    item.site
                );
            };
            let source = ctx.table.get_origin(id).source;
            assert_eq!(ctx.table.get_source(source).name, name);
        }
    }
}
