//! Locale-independent Schema-1 fact & compact number formatting matching
//! `DeclarativeEvaluator+Format.swift` and `providers/SCHEMA.md` 1:1.

use crate::money::group_commas;

#[derive(Debug, Clone)]
pub enum FactValue {
    Number(f64),
    Text(String),
    Bool(bool),
}

pub fn render_text(val: &FactValue) -> Option<String> {
    match val {
        FactValue::Text(s) => Some(s.clone()),
        FactValue::Bool(b) => Some(if *b { "true" } else { "false" }.to_string()),
        FactValue::Number(n) => {
            if !n.is_finite() {
                return None;
            }
            Some(format_plain_number(*n))
        }
    }
}

pub fn render_capitalized(val: &FactValue) -> Option<String> {
    render_text(val).map(|s| capitalize_first(&s))
}

pub fn render_number(val: &FactValue) -> Option<String> {
    let FactValue::Number(n) = val else {
        return None;
    };
    if !n.is_finite() {
        return None;
    }
    Some(format_grouped_half_even(*n, 0, 2))
}

pub fn render_compact(val: &FactValue) -> Option<String> {
    let FactValue::Number(n) = val else {
        return None;
    };
    if !n.is_finite() {
        return None;
    }
    Some(compact(*n))
}

pub fn render_percent(val: &FactValue) -> Option<String> {
    let FactValue::Number(n) = val else {
        return None;
    };
    if !n.is_finite() {
        return None;
    }
    let rounded = n.round() as i64;
    Some(format!("{rounded}%"))
}

pub fn render_yes_no(val: &FactValue) -> Option<String> {
    let FactValue::Bool(b) = val else {
        return None;
    };
    Some(if *b { "Yes" } else { "No" }.to_string())
}

pub fn render_currency(val: &FactValue, currency: Option<&str>) -> Option<String> {
    let FactValue::Number(n) = val else {
        return None;
    };
    if !n.is_finite() {
        return None;
    }
    let Some(code) = currency.filter(|c| !c.is_empty()) else {
        return Some(format_grouped_half_even(*n, 0, 2));
    };

    let formatted = format_grouped_half_even(n.abs(), 2, 2);
    let sign = if *n < 0.0 { "-" } else { "" };
    match currency_symbol(code) {
        Some(sym) => Some(format!("{sign}{sym}{formatted}")),
        None => Some(format!("{sign}{code} {formatted}")),
    }
}

pub fn capitalize_first(text: &str) -> String {
    let mut chars = text.chars();
    match chars.next() {
        None => String::new(),
        Some(first) => first.to_uppercase().to_string() + chars.as_str(),
    }
}

fn currency_symbol(code: &str) -> Option<&'static str> {
    match code {
        "USD" => Some("$"),
        "EUR" => Some("€"),
        "CNY" | "JPY" => Some("¥"),
        "GBP" => Some("£"),
        _ => None,
    }
}

/// Compact number: three significant digits and a unit letter (`950`, `1.2k`, `82.8k`, `14.2M`, `1.39B`, `2.4T`).
pub fn compact(value: f64) -> String {
    if !value.is_finite() {
        return "0".to_string();
    }
    let negative = value < 0.0;
    let magnitude = value.abs();
    if magnitude == 0.0 {
        return "0".to_string();
    }
    const UNITS: &[(f64, &str)] = &[(1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "k")];

    let mut selected = UNITS.iter().position(|&(t, _)| magnitude >= t);
    loop {
        let scaled = selected
            .map(|i| magnitude / UNITS[i].0)
            .unwrap_or(magnitude);
        let exponent = if scaled > 0.0 {
            scaled.log10().floor() as i32
        } else {
            0
        };
        let max_frac = (2 - exponent).clamp(0, 340) as usize;
        let text = format_decimal_half_even(scaled, 0, max_frac, false);
        let rounded = text.parse::<f64>().unwrap_or(scaled);
        if rounded >= 1000.0 {
            if let Some(idx) = selected {
                if idx > 0 {
                    selected = Some(idx - 1);
                    continue;
                }
            } else {
                selected = Some(UNITS.len() - 1); // "k"
                continue;
            }
        }
        let suffix = selected.map(|i| UNITS[i].1).unwrap_or("");
        let sign = if negative { "-" } else { "" };
        return format!("{sign}{text}{suffix}");
    }
}

fn format_plain_number(value: f64) -> String {
    if value == 0.0 {
        return "0".to_string();
    }
    let negative = value < 0.0;
    let (digits, exp) = f64_to_decimal_digits(value.abs());
    let (int_part, mut frac_part) = split_decimal_digits(&digits, exp);
    while frac_part.ends_with('0') {
        frac_part.pop();
    }
    let sign = if negative { "-" } else { "" };
    if frac_part.is_empty() {
        format!("{sign}{int_part}")
    } else {
        format!("{sign}{int_part}.{frac_part}")
    }
}

fn format_grouped_half_even(value: f64, min_frac: usize, max_frac: usize) -> String {
    if value == 0.0 {
        return if min_frac > 0 {
            format!("0.{}", "0".repeat(min_frac))
        } else {
            "0".to_string()
        };
    }
    let negative = value < 0.0;
    let formatted = format_decimal_half_even(value.abs(), min_frac, max_frac, true);
    if negative
        && formatted
            .bytes()
            .any(|b| b != b'0' && b != b'.' && b != b',')
    {
        format!("-{formatted}")
    } else if negative {
        // Negative tiny value that rounded to 0 keeps sign consistent with NumberFormatter (-0 -> 0 for exact 0, -0.00 -> -0.00 only when < 0 in currency; plain number trims -0 to 0).
        formatted
    } else {
        formatted
    }
}

/// Exact decimal half-even rounding on the shortest decimal representation of `abs_val >= 0`.
fn format_decimal_half_even(
    abs_val: f64,
    min_frac: usize,
    max_frac: usize,
    grouped: bool,
) -> String {
    if abs_val == 0.0 {
        return if min_frac > 0 {
            format!("0.{}", "0".repeat(min_frac))
        } else {
            "0".to_string()
        };
    }
    let (sig_digits, exp) = f64_to_decimal_digits(abs_val);
    let (int_str, frac_str) = split_decimal_digits(&sig_digits, exp);

    let (rounded_int, mut rounded_frac) = if frac_str.len() <= max_frac {
        (int_str, frac_str)
    } else {
        round_half_even_strings(&int_str, &frac_str, max_frac)
    };

    while rounded_frac.len() > min_frac && rounded_frac.ends_with('0') {
        rounded_frac.pop();
    }
    while rounded_frac.len() < min_frac {
        rounded_frac.push('0');
    }

    let final_int = if grouped {
        group_commas(&rounded_int)
    } else {
        rounded_int
    };
    if rounded_frac.is_empty() {
        final_int
    } else {
        format!("{final_int}.{rounded_frac}")
    }
}

/// Converts a positive finite `f64` to its shortest round-trip decimal significand and base-10 exponent
/// such that `value == 0.<digits> * 10^exp` (or `<d0>.<d1..> * 10^(exp-1)`).
fn f64_to_decimal_digits(abs_val: f64) -> (Vec<u8>, i32) {
    // Rust's Display for f64 uses Dragonbox/Ryu shortest decimal representation.
    let s = format!("{abs_val:e}");
    let (mantissa, exp_str) = s.split_once('e').unwrap_or((&s, "0"));
    let base_exp: i32 = exp_str.parse().unwrap_or(0);
    let mut digits = Vec::with_capacity(mantissa.len());
    let mut dot_pos: Option<usize> = None;
    for ch in mantissa.bytes() {
        if ch == b'.' {
            dot_pos = Some(digits.len());
        } else if ch.is_ascii_digit() {
            digits.push(ch - b'0');
        }
    }
    let int_digits = dot_pos.unwrap_or(digits.len()) as i32;
    let total_exp = base_exp + int_digits;
    (digits, total_exp)
}

fn split_decimal_digits(digits: &[u8], exp: i32) -> (String, String) {
    if exp <= 0 {
        let leading_zeros = (-exp) as usize;
        let mut frac = String::with_capacity(leading_zeros + digits.len());
        for _ in 0..leading_zeros {
            frac.push('0');
        }
        for &d in digits {
            frac.push((b'0' + d) as char);
        }
        ("0".to_string(), frac)
    } else {
        let split = exp as usize;
        if split >= digits.len() {
            let mut int_s = String::with_capacity(split);
            for &d in digits {
                int_s.push((b'0' + d) as char);
            }
            for _ in digits.len()..split {
                int_s.push('0');
            }
            (int_s, String::new())
        } else {
            let mut int_s = String::with_capacity(split);
            for &d in &digits[..split] {
                int_s.push((b'0' + d) as char);
            }
            let mut frac = String::with_capacity(digits.len() - split);
            for &d in &digits[split..] {
                frac.push((b'0' + d) as char);
            }
            (int_s, frac)
        }
    }
}

fn round_half_even_strings(int_str: &str, frac_str: &str, keep: usize) -> (String, String) {
    let mut all: Vec<u8> = Vec::with_capacity(int_str.len() + keep);
    for b in int_str.bytes() {
        all.push(b - b'0');
    }
    for b in frac_str.bytes().take(keep) {
        all.push(b - b'0');
    }

    let rest = &frac_str.as_bytes()[keep..];
    let first_dropped = rest[0] - b'0';
    let any_nonzero_after = rest[1..].iter().any(|&b| b != b'0');
    let last_kept_odd = all.last().copied().unwrap_or(0) % 2 == 1;

    let round_up =
        first_dropped > 5 || (first_dropped == 5 && (any_nonzero_after || last_kept_odd));

    if round_up {
        let mut carry = 1u8;
        for digit in all.iter_mut().rev() {
            let sum = *digit + carry;
            if sum >= 10 {
                *digit = sum - 10;
                carry = 1;
            } else {
                *digit = sum;
                carry = 0;
                break;
            }
        }
        if carry > 0 {
            all.insert(0, 1);
        }
    }

    let int_len = all.len() - keep;
    let mut new_int = String::with_capacity(int_len);
    for &d in &all[..int_len] {
        new_int.push((b'0' + d) as char);
    }
    let mut new_frac = String::with_capacity(keep);
    for &d in &all[int_len..] {
        new_frac.push((b'0' + d) as char);
    }
    (new_int, new_frac)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn compact_and_currency_match_schema_examples() {
        assert_eq!(compact(950.0), "950");
        assert_eq!(compact(1_200.0), "1.2k");
        assert_eq!(compact(12_400.0), "12.4k");
        assert_eq!(compact(82_769.0), "82.8k");
        assert_eq!(compact(310_000.0), "310k");
        assert_eq!(compact(14_200_000.0), "14.2M");
        assert_eq!(compact(1_390_000_000.0), "1.39B");
        assert_eq!(compact(2_400_000_000_000.0), "2.4T");
        assert_eq!(compact(999_600.0), "1M");

        assert_eq!(
            render_currency(&FactValue::Number(1250.75), Some("USD")).as_deref(),
            Some("$1,250.75")
        );
        assert_eq!(
            render_currency(&FactValue::Number(-1.0), Some("USD")).as_deref(),
            Some("-$1.00")
        );
        assert_eq!(
            render_currency(&FactValue::Number(-12.0), Some("BRL")).as_deref(),
            Some("-BRL 12.00")
        );
        assert_eq!(
            render_currency(&FactValue::Number(88.2), Some("CNY")).as_deref(),
            Some("¥88.20")
        );
        assert_eq!(
            render_number(&FactValue::Number(1250.5)).as_deref(),
            Some("1,250.5")
        );
    }
}
