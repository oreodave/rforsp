 ___________________________________
/\                                  \
\_|       ______                    |
  |      |  ____|                   |
  |  _ __| |__ ___  _ __ ___ _ __   |
  | | '__|  __/ _ \| '__/ __| '_ \  |
  | | |  | | | (_) | |  \__ \ |_) | |
  | |_|  |_|  \___/|_|  |___/ .__/  |
  |                         | |     |
  |                         |_|     |
  |   ______________________________|_
   \_/________________________________/


rForsp is an offshoot language based on Forsp, the work of `xorvoid` (Anthony
Bonkoski).  This repository was forked from `xorvoid/forsp` [1].  For an
exploration into Forsp itself, there is no better article than the original blog
post [2].  Both the original repository as well as the article are extremely
small reads and magnificently simple to understand, so I highly recommend
looking at them before exploring this repository.

rForsp has:
- Function abstraction like Lisp
- Function application like Forth
- An environment structure like Lisp
- Lexically-scoped closures like Lisp (Scheme)
- A value/operand stack like Forth
- An ability to express the Lambda Calculus
- A Call-By-Push-Value evaluation order

----------------------------------------------------------------------
Raison d'être
----------------------------------------------------------------------
rForsp is an exploration into whether Forsp can be more than a minimalist toy
language.  I think there is something really special here, and I would like to
put the work in to see if it can actually be made into something more capable.

To this end, I hope to introduce many language changes and optimisations to make
the language more competitive against others.  In a sense I am refining the core
Forsp language - hence the name rForsp for a Refined Forsp.

--------------------------------------------------------------------------------
Requirements
--------------------------------------------------------------------------------
- `rustc` (version 1.100.0 has been tested)
- `cargo` (version 1.100.0 has been tested)

--------------------------------------------------------------------------------
Building
--------------------------------------------------------------------------------
First run:
┌────
│ ./scripts/verify
└────

This should not fail on any release, but it's better to be safe than sorry.
Once finished, simply run:
┌────
│ cargo build --release
└────
... which will compile a binary in `./target/release/rforsp`.


--------------------------------------------------------------------------------
Running
--------------------------------------------------------------------------------
To run a specific example:
┌────
│ cargo run --release -- ./examples/factorial.rfp
└────

A variety of options are available in the default interpreter
┌────
│ cargo run -- --help
└────

To compile all the examples:
┌────
│ ./scripts/examples
└────

Any arguments you wish to pass to the compiler can be passed directly to
`./scripts/examples'.

--------------------------------------------------------------------------------
Development
--------------------------------------------------------------------------------
Please setup the correct pre-commit hooks before starting any development:
┌────
│ git config --local core.hooksPath .githooks
└────

I also recommend setting up the `cargo-llvm-cov` tool as it provides useful test
coverage statistics:
┌────
│ cargo install cargo-llvm-cov
└────

Run:
┌────
│ ./scripts/verify
└────
... whenever pushing to remote.

--------------------------------------------------------------------------------
Links
--------------------------------------------------------------------------------
[1] - https://github.com/xorvoid/forsp
[2] - https://xorvoid.com/forsp.html
