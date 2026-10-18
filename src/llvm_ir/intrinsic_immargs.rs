//! Generated immediate-parameter contracts, independent of IR symbol storage.
mod generated;

/// A known intrinsic family's immediate-argument positions. These facts come
/// from LLVM TableGen; other attributes and complete intrinsic signatures are
/// not modeled here. Names are actual LLVM symbol data, not opcode spellings.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IntrinsicImmediateParameters {
    name: &'static str,
    overloaded: bool,
    mask: u32,
}
impl IntrinsicImmediateParameters {
    /// Recognize an exact family name or a mangled overload suffix. The longest
    /// known family wins; a non-overloaded name never accepts an extra suffix.
    /// Known non-immediate descendants block shorter overloaded prefixes.
    /// This does not validate type mangling or an intrinsic's full signature.
    /// None means no generated immediate contract, not an unknown intrinsic.
    pub fn lookup(name: &str) -> Option<Self> {
        if !name.starts_with("llvm.") {
            return None;
        }
        let mut stem = name;
        loop {
            if let Ok(index) = generated::FAMILIES.binary_search_by(|entry| entry.0.cmp(stem)) {
                let (family, overloaded, mask) = generated::FAMILIES[index];
                return (stem == name || overloaded).then_some(Self {
                    name: family,
                    overloaded,
                    mask,
                });
            }
            stem = stem.rsplit_once('.')?.0;
        }
    }
    pub fn name(self) -> &'static str {
        self.name
    }
    pub fn is_overloaded(self) -> bool {
        self.overloaded
    }
    pub fn requires_immediate(self, index: usize) -> bool {
        index < 32 && self.mask & (1_u32 << index) != 0
    }
    pub fn indices(self) -> impl Iterator<Item = usize> {
        (0..32).filter(move |&index| self.requires_immediate(index))
    }
    /// All generated families with an immediate parameter, in symbol order.
    pub fn all() -> impl Iterator<Item = Self> {
        generated::FAMILIES
            .iter()
            .filter(|entry| entry.2 != 0)
            .map(|&(name, overloaded, mask)| Self {
                name,
                overloaded,
                mask,
            })
    }
}
