//! Command-line feature names, closed implications and CPU defaults.
pub struct FeatureSet {
    pub name: &'static str,
    pub features: &'static [&'static str],
}

include!(concat!(env!("OUT_DIR"), "/aarch64_tables/features.rs"));

#[test]
fn cpu_defaults_and_transitive_implications() {
    assert!(
        CPU_FEATURES
            .iter()
            .find(|c| c.name == "generic")
            .unwrap()
            .features
            .contains(&"neon")
    );
    let sve2 = IMPLIES.iter().find(|f| f.name == "sve2").unwrap();
    assert!(sve2.features.contains(&"sve") && sve2.features.contains(&"fp-armv8"));
}
