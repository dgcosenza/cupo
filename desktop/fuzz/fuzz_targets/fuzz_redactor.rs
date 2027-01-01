#![no_main]

use cupo_core::redactor::SecretRedactor;
use libfuzzer_sys::fuzz_target;

fuzz_target!(|data: &[u8]| {
    if let Ok(input) = std::str::from_utf8(data) {
        let once = SecretRedactor::redact(input);
        let twice = SecretRedactor::redact(&once);
        assert_eq!(once, twice, "SecretRedactor::redact must be idempotent");
    }
});
