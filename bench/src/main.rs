use clap::Parser;

fn main() {
    // `try_parse` reports usage errors itself: help/version exit 0, every
    // other parse error exits 2 (documented exit-code contract).
    let cli = match pkg::cli::Cli::try_parse() {
        Ok(cli) => cli,
        Err(err) => err.exit(),
    };
    std::process::exit(pkg::run(cli));
}
