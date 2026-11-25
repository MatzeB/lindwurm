//! LEB128 encodings (Python `debuginfo/leb128.py`): `uleb128(300)` is `[0xac, 0x02]`,
//! `sleb128(-1)` is `[0x7f]`.

pub fn uleb128(mut value: u128) -> Vec<u8> {
    let mut out = Vec::new();
    loop {
        let byte = (value & 0x7F) as u8;
        value >>= 7;
        if value != 0 {
            out.push(byte | 0x80);
        } else {
            out.push(byte);
            return out;
        }
    }
}

pub fn sleb128(mut value: i128) -> Vec<u8> {
    let mut out = Vec::new();
    loop {
        let byte = (value & 0x7F) as u8;
        value >>= 7;
        let done = (value == 0 && byte & 0x40 == 0) || (value == -1 && byte & 0x40 != 0);
        out.push(if done { byte } else { byte | 0x80 });
        if done {
            return out;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encodings() {
        assert_eq!(uleb128(300), [0xac, 0x02]);
        assert_eq!(uleb128(0), [0]);
        assert_eq!(sleb128(-1), [0x7f]);
        assert_eq!(sleb128(64), [0xc0, 0x00]);
        assert_eq!(sleb128(-128), [0x80, 0x7f]);
    }
}
