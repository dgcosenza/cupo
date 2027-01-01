use cupo_core::redactor::SecretRedactor;

struct Lcg(u64);

impl Lcg {
    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
        self.0
    }

    fn token(&mut self, len: usize) -> String {
        const ALPHABET: &[u8] = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
        (0..len)
            .map(|_| {
                let idx = (self.next_u64() as usize) % ALPHABET.len();
                ALPHABET[idx] as char
            })
            .collect()
    }
}

#[test]
fn fuzz_secret_redactor_idempotency_and_leak_prevention() {
    let mut rng = Lcg(0x5EED_CAFE_1234_5678);
    let prefixes = [
        "Bearer ",
        "Authorization: Bearer ",
        "sk-ant-",
        "sk-or-v1-",
        "ghp_",
        "github_pat_",
        "xai-",
        "ya29.",
        "?access_token=",
        "&api_key=",
    ];

    for _ in 0..500 {
        let prefix = prefixes[(rng.next_u64() as usize) % prefixes.len()];
        let secret_len = 16 + ((rng.next_u64() as usize) % 24);
        let secret = rng.token(secret_len);
        let payload = format!("log entry prefix {prefix}{secret} trailing context");

        let redacted = SecretRedactor::redact(&payload);
        assert!(
            !redacted.contains(&secret),
            "SecretRedactor leaked credential fragment for prefix {prefix}"
        );
        assert!(
            redacted.contains(SecretRedactor::MASK),
            "SecretRedactor did not emit mask for prefix {prefix}"
        );
        assert_eq!(
            redacted,
            SecretRedactor::redact(&redacted),
            "SecretRedactor must be idempotent"
        );
    }
}
