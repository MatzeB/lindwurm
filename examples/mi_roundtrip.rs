//! `cargo run --example mi_roundtrip -- [--out DIR] file.mi...`: parse, verify and print each
//! file. With `--out`, the printed text goes to DIR/<path with '/' replaced by "__">, for
//! comparison with Python's canonical output. Reports parse failures, verifier errors and
//! whether printing is stable (print, parse and print again).

fn main() {
    let mut out_dir = None;
    let mut paths = Vec::new();
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        if arg == "--out" {
            out_dir = args.next();
        } else {
            paths.push(arg);
        }
    }
    let (mut ok, mut unstable, mut failed) = (0, 0, 0);
    for path in &paths {
        let text = std::fs::read_to_string(path).expect("readable file");
        let module = match llparse::mir_parse::parse_file(&text) {
            Ok(module) => module,
            Err(error) => {
                failed += 1;
                println!("PARSE {path}: {error}");
                continue;
            }
        };
        if let Some(error) = module.verify().first() {
            println!("VERIFY {path}: {}", error.message);
        }
        let printed = llparse::mir_print::print_file(&module).into_utf8().unwrap();
        if let Some(dir) = &out_dir {
            std::fs::write(format!("{dir}/{}", path.replace('/', "__")), &printed)
                .expect("writable output");
        }
        match llparse::mir_parse::parse_file(&printed)
            .map(|m| llparse::mir_print::print_file(&m).into_utf8().unwrap())
        {
            Ok(again) if again == printed => ok += 1,
            Ok(_) => {
                unstable += 1;
                println!("UNSTABLE {path}");
            }
            Err(error) => {
                unstable += 1;
                println!("REPARSE {path}: {error}");
            }
        }
    }
    println!(
        "{ok} stable, {unstable} unstable, {failed} failed of {}",
        paths.len()
    );
}
