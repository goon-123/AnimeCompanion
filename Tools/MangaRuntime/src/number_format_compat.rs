//! `java.text.NumberFormat`, `DecimalFormat` and `DecimalFormatSymbols`,
//! formatting and parsing in the caller's locale.
//!
//! Keiyoushi's shared library writes ratings, views and follower counts into a
//! description with `NumberFormat.getIntegerInstance(Locale.getDefault())`, so
//! every package built with it needs this class. The pinned runtime had only
//! `DecimalFormat(String).format`, always with English separators.
//!
//! Results follow Android, which formats through ICU: separators and digits
//! are CLDR's for the locale, and a `double` is rounded from its shortest
//! decimal form (half-even unless `setRoundingMode` says otherwise).
use dexvm::vm::{error::JvmError, object::Native, NatErr, NativeEntry, NativeFn, Vm};
use dexvm::JValue;
use num_bigint::BigInt;
use serde::{Deserialize, Serialize};

type R = Result<JValue, NatErr>;
const NUMBER: &str = "Ljava/text/NumberFormat;";
const DECIMAL: &str = "Ljava/text/DecimalFormat;";
const SYMBOLS: &str = "Ljava/text/DecimalFormatSymbols;";
const FORMAT: &str = "Ljava/text/Format;";
const POSITION: &str = "Ljava/text/ParsePosition;";
const PARSE_ERROR: &str = "Ljava/text/ParseException;";
const MODE: &str = "Ljava/math/RoundingMode;";
const NARROW: char = '\u{202f}';
const NBSP: char = '\u{a0}';
/// ICU's and Java's own limits are higher; no page prints this many digits.
const MOST_DIGITS: usize = 400;
const MOST_TEXT: usize = 65_536;

/// A locale's number symbols.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Symbols {
    decimal: char,
    group: char,
    minus: String,
    percent: char,
    zero: char,
    currency: String,
    infinity: String,
    nan: String,
}
impl Default for Symbols {
    fn default() -> Self {
        Self {
            decimal: '.',
            group: ',',
            minus: "-".into(),
            percent: '%',
            zero: '0',
            currency: "¤".into(),
            infinity: "∞".into(),
            nan: "NaN".into(),
        }
    }
}

/// A formatter's settings. An object keeps them as text, so every call reads
/// what the last setter left.
#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
struct Style {
    symbols: Symbols,
    /// Affixes, with `%`, `‰`, `-` and `¤` still to be replaced by symbols.
    prefix: String,
    suffix: String,
    /// None: the positive affixes with a minus sign in front.
    negative: Option<(String, String)>,
    multiplier: i64,
    min_integer: usize,
    max_integer: usize,
    min_fraction: usize,
    max_fraction: usize,
    grouping: bool,
    group_size: usize,
    /// Groups after the first: two digits in India.
    second_group: usize,
    /// Smallest number of exponent digits of a scientific pattern.
    exponent: Option<usize>,
    integer_only: bool,
    big: bool,
    always_point: bool,
    /// Java's `RoundingMode` ordinal.
    rounding: i32,
}

/// A number in decimal digits: `digits` with `scale` of them after the point.
#[derive(Clone, Debug, PartialEq)]
struct Digits {
    negative: bool,
    digits: Vec<u8>,
    scale: i64,
}
enum Number {
    Finite(Digits),
    Infinite(bool),
    NaN,
}

fn npe(vm: &mut Vm) -> NatErr {
    NatErr::Throw(vm.err_npe())
}
fn iae(vm: &mut Vm, message: &str) -> NatErr {
    NatErr::Throw(vm.err_iae(message))
}
fn charge(vm: &mut Vm, units: usize) -> Result<(), NatErr> {
    let cost = 1 + units as i64 / 8;
    if vm.budget < cost {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    vm.budget -= cost;
    Ok(())
}

// MARK: Locales

/// CLDR's separators, minus sign and digits for a language and region.
fn symbols_for(language: &str, country: &str) -> Symbols {
    let latin = |decimal, group| Symbols {
        decimal,
        group,
        ..Symbols::default()
    };
    let native = |zero, decimal, group| Symbols {
        decimal,
        group,
        zero,
        ..Symbols::default()
    };
    let mut symbols = match (language, country) {
        ("en", "ZA") => latin(',', NBSP),
        ("en", "AT" | "SE" | "FI") => latin(',', NBSP),
        ("en", "DE" | "NL" | "DK" | "BE" | "SI") => latin(',', '.'),
        ("en", "CH") => latin('.', '’'),
        ("de", "CH" | "LI") | ("it", "CH") => latin('.', '’'),
        ("de", "AT") => latin(',', NBSP),
        ("fr", "CA") => latin(',', NBSP),
        ("fr", _) => latin(',', NARROW),
        ("pt", "PT" | "AO" | "MZ" | "CV" | "CH" | "LU") => latin(',', NBSP),
        (
            "es",
            "MX" | "US" | "419" | "PR" | "GT" | "HN" | "NI" | "PA" | "PE" | "SV" | "DO" | "CU",
        ) => latin('.', ','),
        ("es", "CR") => latin(',', NBSP),
        (
            "de" | "es" | "it" | "pt" | "nl" | "id" | "tr" | "vi" | "el" | "da" | "hr" | "sl"
            | "ro" | "sr" | "bs" | "mk" | "gl" | "ca" | "is" | "az" | "fo" | "eu" | "jv" | "kl",
            _,
        ) => latin(',', '.'),
        (
            "ru" | "uk" | "pl" | "cs" | "sk" | "bg" | "hu" | "fi" | "sv" | "nb" | "no" | "nn"
            | "lv" | "et" | "lt" | "be" | "kk" | "ky" | "uz" | "hy" | "ka" | "sq" | "af" | "eo",
            _,
        ) => latin(',', NBSP),
        ("ar", "AE") => latin('.', ','),
        ("ar", "DZ" | "MA" | "TN" | "LY" | "EH") => latin(',', '.'),
        ("ar", _) => native('٠', '٫', '٬'),
        ("fa", _) => native('۰', '٫', '٬'),
        ("bn", _) => native('০', '.', ','),
        ("mr" | "ne", _) => native('०', '.', ','),
        ("my", _) => native('၀', '.', ','),
        _ => Symbols::default(),
    };
    symbols.minus = match language {
        "sv" | "nb" | "no" | "nn" | "fi" | "et" | "lt" | "sl" | "hr" | "eu" | "fo" => "−".into(),
        "fa" => "\u{200e}−".into(),
        "he" => "\u{200e}-".into(),
        "ar" if symbols.zero != '0' => "\u{61c}-".into(),
        "ar" => "\u{200e}-".into(),
        _ => "-".into(),
    };
    symbols.currency = currency(language, country).0.into();
    symbols
}

/// A region's currency as its own language writes it, and its decimals.
fn currency(language: &str, country: &str) -> (&'static str, usize) {
    match country {
        "US" => ("$", 2),
        "CA" | "AU" | "NZ" | "MX" | "SG" | "HK" | "TW" | "AR" | "CL" | "CO" => {
            ("$", if country == "CL" { 0 } else { 2 })
        }
        "GB" => ("£", 2),
        "JP" => (if language == "ja" { "￥" } else { "¥" }, 0),
        "CN" => ("¥", 2),
        "KR" => ("₩", 0),
        "IN" => ("₹", 2),
        "BR" => ("R$", 2),
        "RU" => ("₽", 2),
        "PL" => ("zł", 2),
        "TR" => ("₺", 2),
        "VN" => ("₫", 0),
        "ID" => ("Rp", 2),
        "TH" => ("฿", 2),
        "PH" => ("₱", 2),
        "UA" => ("₴", 2),
        "IL" => ("₪", 2),
        "CH" | "LI" => ("CHF", 2),
        "SE" | "NO" => ("kr", 2),
        "DK" => ("kr.", 2),
        "CZ" => ("Kč", 2),
        "HU" => ("Ft", 2),
        "AT" | "BE" | "CY" | "DE" | "EE" | "ES" | "FI" | "FR" | "GR" | "HR" | "IE" | "IT"
        | "LT" | "LU" | "LV" | "MT" | "NL" | "PT" | "SI" | "SK" => ("€", 2),
        _ => ("¤", 2),
    }
}

/// Indian grouping (12,34,567) where CLDR's pattern has it.
fn grouping_pattern(language: &str, country: &str) -> &'static str {
    match (language, country) {
        ("hi" | "bn" | "mr" | "ta" | "te" | "gu" | "kn" | "ml" | "pa" | "ne", _) | ("en", "IN") => {
            "#,##,##0"
        }
        _ => "#,##0",
    }
}

fn percent_pattern(language: &str, base: &str) -> String {
    match language {
        "de" | "es" | "ru" | "sv" | "nb" | "no" | "nn" | "fi" | "da" | "cs" | "sk" | "lt"
        | "ro" | "sl" | "hr" | "ca" | "gl" | "be" | "hy" | "bs" => {
            format!("{base}{NBSP}%")
        }
        "fr" => format!("{base}{NARROW}%"),
        "tr" => format!("%{base}"),
        "eu" => format!("%{NBSP}{base}"),
        _ => format!("{base}%"),
    }
}

fn currency_pattern(language: &str, country: &str, base: &str) -> String {
    let point = match currency(language, country).1 {
        0 => String::new(),
        places => format!(".{}", "0".repeat(places)),
    };
    match (language, country) {
        ("de", "CH" | "LI") | ("nl" | "nb" | "no", _) => {
            format!("¤{NBSP}{base}{point};¤{NBSP}-{base}{point}")
        }
        ("de", "AT") | ("pt", "BR") | ("id", _) | ("es", "AR" | "CO") => {
            format!("¤{NBSP}{base}{point}")
        }
        ("en" | "ja" | "zh" | "ko" | "th" | "hi" | "tr" | "ms" | "fil", _)
        | ("es", "MX" | "US" | "419" | "CL") => format!("¤{base}{point}"),
        _ => format!("{base}{point}{NBSP}¤"),
    }
}

fn locale(vm: &mut Vm, args: &[JValue]) -> Result<(String, String), NatErr> {
    match args.last() {
        Some(value) => super::locale_compat::language_and_country(vm, *value),
        None => Ok(super::locale_compat::default_language_and_country()),
    }
}

// MARK: Patterns

impl Style {
    /// Reads a DecimalFormat pattern, as `applyPattern` does.
    fn pattern(text: &str, symbols: Symbols) -> Result<Self, String> {
        let mut style = Style {
            symbols,
            prefix: String::new(),
            suffix: String::new(),
            negative: None,
            multiplier: 1,
            min_integer: 0,
            max_integer: usize::MAX,
            min_fraction: 0,
            max_fraction: 0,
            grouping: false,
            group_size: 3,
            second_group: 3,
            exponent: None,
            integer_only: false,
            big: false,
            always_point: false,
            rounding: 6,
        };
        let malformed = || format!("Malformed pattern \"{text}\"");
        let mut halves = split_pattern(text).into_iter();
        let (prefix, number, suffix) = halves.next().unwrap_or_default();
        if let Some((minus_prefix, _, minus_suffix)) = halves.next() {
            // Java ignores a negative half that only repeats the positive one.
            if (&minus_prefix, &minus_suffix) != (&prefix, &suffix) {
                style.negative = Some((minus_prefix, minus_suffix));
            }
        }
        if halves.next().is_some() {
            return Err(malformed());
        }
        style.multiplier = match format!("{prefix}{suffix}") {
            affixes if affixes.contains('%') => 100,
            affixes if affixes.contains('‰') => 1000,
            _ => 1,
        };
        (style.prefix, style.suffix) = (prefix, suffix);
        if number.is_empty() {
            // An empty pattern shows every digit.
            style.max_fraction = 340;
            style.grouping = text.is_empty();
            return Ok(style);
        }
        let (number, exponent) = match number.split_once('E') {
            Some((number, zeros)) if !zeros.is_empty() && zeros.bytes().all(|b| b == b'0') => {
                (number.to_owned(), Some(zeros.len()))
            }
            Some(_) => return Err(malformed()),
            None => (number, None),
        };
        style.exponent = exponent;
        let (whole, fraction) = match number.split_once('.') {
            Some((whole, fraction)) => (whole, fraction),
            None => (number.as_str(), ""),
        };
        if fraction.contains([',', '.'])
            || fraction.trim_start_matches('0').contains('0')
            || whole.replace(',', "").trim_start_matches('#').contains('#')
            || whole.ends_with(',')
        {
            return Err(malformed());
        }
        style.min_integer = whole.matches('0').count();
        style.min_fraction = fraction.matches('0').count();
        style.max_fraction = fraction.len();
        if exponent.is_some() {
            let shown = whole.replace(',', "").len();
            style.max_integer = if shown > style.min_integer {
                shown
            } else {
                style.min_integer
            };
        }
        let mut groups = whole.rsplit(',').map(str::len);
        let last = groups.next().unwrap_or(0);
        if whole.contains(',') {
            style.grouping = true;
            style.group_size = last;
            let second = groups.next().unwrap_or(last);
            // The leftmost group of "#,##0" is not a group size of its own.
            style.second_group = if whole.matches(',').count() > 1 {
                second
            } else {
                last
            };
        }
        if style.min_integer == 0 && style.max_fraction == 0 {
            // "#" still shows a 0 for zero.
            style.min_integer = 1;
        }
        Ok(style)
    }

    fn to_pattern(&self) -> String {
        let mut whole = "0".repeat(self.min_integer);
        if self.grouping {
            let wanted = self.group_size
                + self.second_group.max(1)
                + usize::from(self.second_group != self.group_size);
            while whole.len() < wanted.min(64) {
                whole.insert(0, '#');
            }
            let mut out = String::new();
            for (index, ch) in whole.chars().enumerate() {
                if index > 0 && self.boundary(whole.len() - index) {
                    out.push(',');
                }
                out.push(ch);
            }
            if self.second_group == self.group_size {
                // "###,##0" is written "#,##0".
                let cut = out.find(',').unwrap_or(0).saturating_sub(1);
                out = out[cut..].to_owned();
            }
            whole = out;
        } else if self.exponent.is_none() {
            whole.insert(0, '#');
        }
        if self.max_fraction > 0 {
            whole.push('.');
            whole.push_str(&"0".repeat(self.min_fraction));
            whole.push_str(
                &"#".repeat(self.max_fraction.saturating_sub(self.min_fraction).min(340)),
            );
        }
        if let Some(zeros) = self.exponent {
            whole.push('E');
            whole.push_str(&"0".repeat(zeros));
        }
        let mut out = format!("{}{whole}{}", self.prefix, self.suffix);
        if let Some((prefix, suffix)) = &self.negative {
            out.push_str(&format!(";{prefix}{whole}{suffix}"));
        }
        out
    }

    /// Whether a separator goes before the last `left` digits.
    fn boundary(&self, left: usize) -> bool {
        self.group_size > 0
            && left >= self.group_size
            && (left - self.group_size).is_multiple_of(self.second_group.max(1))
    }

    fn affix(&self, text: &str) -> String {
        let mut out = String::new();
        let mut quoted = false;
        for ch in text.chars() {
            match ch {
                '\'' => quoted = !quoted,
                '\u{1}' => out.push('\''),
                '%' if !quoted => out.push(self.symbols.percent),
                '-' if !quoted => out.push_str(&self.symbols.minus),
                '¤' if !quoted => out.push_str(&self.symbols.currency),
                _ => out.push(ch),
            }
        }
        out
    }
    fn affixes(&self, negative: bool) -> (String, String) {
        match (&self.negative, negative) {
            (Some((prefix, suffix)), true) => (self.affix(prefix), self.affix(suffix)),
            (None, true) => (
                format!("{}{}", self.symbols.minus, self.affix(&self.prefix)),
                self.affix(&self.suffix),
            ),
            _ => (self.affix(&self.prefix), self.affix(&self.suffix)),
        }
    }

    fn digit(&self, value: u8) -> char {
        char::from_u32(self.symbols.zero as u32 + u32::from(value)).unwrap_or('0')
    }

    /// Err: `UNNECESSARY` rounding that would be necessary.
    fn format(&self, number: Number) -> Result<String, ()> {
        let mut number = match number {
            Number::NaN => return Ok(self.symbols.nan.clone()),
            Number::Infinite(negative) => {
                let (prefix, suffix) = self.affixes(negative);
                return Ok(format!("{prefix}{}{suffix}", self.symbols.infinity));
            }
            Number::Finite(number) => number,
        };
        if self.multiplier != 1 {
            number = number.times(self.multiplier);
        }
        let negative = number.negative;
        let body = match self.exponent {
            Some(places) => self.scientific(number, places)?,
            None => {
                let places = self.max_fraction.min(MOST_DIGITS) as i64;
                self.plain(number.round(places, self.rounding)?)
            }
        };
        let (prefix, suffix) = self.affixes(negative);
        Ok(format!("{prefix}{body}{suffix}"))
    }

    fn plain(&self, number: Digits) -> String {
        let (whole, mut fraction) = number.split();
        while fraction.len() > self.min_fraction && fraction.last() == Some(&0) {
            fraction.pop();
        }
        while fraction.len() < self.min_fraction.min(MOST_DIGITS) {
            fraction.push(0);
        }
        let mut whole: Vec<u8> = whole.into_iter().skip_while(|d| *d == 0).collect();
        while whole.len() < self.min_integer.min(MOST_DIGITS) {
            whole.insert(0, 0);
        }
        if whole.len() > self.max_integer {
            whole.drain(..whole.len() - self.max_integer);
        }
        if whole.is_empty() && fraction.is_empty() {
            whole.push(0);
        }
        let mut out = String::new();
        for (index, value) in whole.iter().enumerate() {
            if index > 0 && self.grouping && self.boundary(whole.len() - index) {
                out.push(self.symbols.group);
            }
            out.push(self.digit(*value));
        }
        if !fraction.is_empty() || self.always_point {
            out.push(self.symbols.decimal);
        }
        out.extend(fraction.iter().map(|value| self.digit(*value)));
        out
    }

    fn scientific(&self, number: Digits, places: usize) -> Result<String, ()> {
        let number = number.trimmed();
        let zero = number.digits.iter().all(|d| *d == 0);
        // Digits before the point: a multiple of the integer digits for an
        // engineering pattern such as "##0.###E0".
        let magnitude = number.digits.len() as i64 - number.scale;
        let (step, lead) = if self.max_integer > self.min_integer && self.max_integer > 1 {
            (self.max_integer as i64, 1)
        } else {
            (1, self.min_integer.max(1) as i64)
        };
        let exponent = |magnitude: i64| {
            if zero {
                0
            } else if step > 1 {
                (magnitude - 1).div_euclid(step) * step
            } else {
                magnitude - lead
            }
        };
        let shift = |power: i64| Digits {
            scale: number.scale + power,
            ..number.clone()
        };
        let most = if step > 1 {
            // Significant digits: minInt + maxFrac, as Java documents.
            let whole = magnitude - exponent(magnitude);
            (self.min_integer + self.max_fraction) as i64 - whole
        } else {
            self.max_fraction as i64
        };
        let mut power = exponent(magnitude);
        let mut rounded = shift(power).round(most.max(0), self.rounding)?;
        let size = rounded.clone().trimmed();
        let grown = size.digits.len() as i64 - size.scale + power;
        if !zero && exponent(grown) != power {
            // 9.99 became 10.0.
            power = exponent(grown);
            rounded = shift(power).round(most.max(0), self.rounding)?;
        }
        let plain = Style {
            grouping: false,
            max_integer: usize::MAX,
            ..self.clone()
        };
        let mut out = plain.plain(rounded);
        out.push('E');
        if power < 0 {
            out.push_str(&self.symbols.minus);
        }
        let digits = format!("{:0places$}", power.unsigned_abs());
        out.extend(digits.bytes().map(|b| self.digit(b - b'0')));
        Ok(out)
    }

    /// Reads a number at `start` (a character index): the number and where it
    /// ends, or where reading failed.
    fn parse(&self, text: &[char], start: usize) -> Result<(Number, usize), usize> {
        let starts = |at: usize, wanted: &str| {
            let wanted: Vec<char> = wanted.chars().collect();
            text.len() >= at + wanted.len()
                && text[at..]
                    .iter()
                    .zip(&wanted)
                    .all(|(a, b)| same_symbol(*a, *b))
        };
        let (plus, minus) = (self.affixes(false), self.affixes(true));
        let positive = starts(start, &plus.0);
        let negative = starts(start, &minus.0);
        // The longer matching prefix decides, as in Java.
        let mut is_negative = negative && (!positive || minus.0.len() > plus.0.len());
        if !positive && !negative {
            return Err(start);
        }
        let prefix = if is_negative { &minus.0 } else { &plus.0 };
        let mut at = start + prefix.chars().count();
        let number = if starts(at, &self.symbols.nan) {
            return Ok((Number::NaN, at + self.symbols.nan.chars().count()));
        } else if starts(at, &self.symbols.infinity) {
            at += self.symbols.infinity.chars().count();
            None
        } else {
            let (number, end) = self.read_digits(text, at).ok_or(at)?;
            at = end;
            Some(number)
        };
        let fits = (starts(at, &plus.1), starts(at, &minus.1));
        if positive && negative && plus.0 == minus.0 {
            // "(5)" style patterns differ only in what follows.
            is_negative = fits.1 && (!fits.0 || minus.1.len() > plus.1.len());
        }
        if !(if is_negative { fits.1 } else { fits.0 }) {
            return Err(at);
        }
        at += if is_negative { &minus.1 } else { &plus.1 }.chars().count();
        Ok((
            match number {
                Some(number) => Number::Finite(
                    Digits {
                        negative: is_negative,
                        ..number
                    }
                    .over(self.multiplier),
                ),
                None => Number::Infinite(is_negative),
            },
            at,
        ))
    }

    fn read_digits(&self, text: &[char], start: usize) -> Option<(Digits, usize)> {
        let (mut digits, mut scale, mut at) = (Vec::new(), 0_i64, start);
        let mut point = false;
        let value = |ch: char| digit_value(ch, self.symbols.zero);
        while let Some(ch) = text.get(at).copied() {
            if let Some(digit) = value(ch) {
                digits.push(digit);
                scale += i64::from(point);
            } else if !point && same_symbol(ch, self.symbols.decimal) {
                if self.integer_only {
                    break;
                }
                point = true;
            } else if !point
                && self.grouping
                && !digits.is_empty()
                && same_symbol(ch, self.symbols.group)
                && text.get(at + 1).copied().and_then(value).is_some()
            {
                // A separator counts only between digits: "1,234, 5" ends at 1234.
            } else {
                break;
            }
            at += 1;
        }
        if digits.is_empty() {
            return None;
        }
        if text.get(at) == Some(&'E') {
            let negative = text.get(at + 1).is_some_and(|c| same_symbol(*c, '-'));
            let first = at + 1 + usize::from(negative);
            let mut end = first;
            let mut exponent = 0_i64;
            while let Some(digit) = text.get(end).copied().and_then(value) {
                exponent = (exponent * 10 + i64::from(digit)).min(100_000);
                end += 1;
            }
            if end > first {
                scale -= if negative { -exponent } else { exponent };
                at = end;
            }
        }
        Some((
            Digits {
                negative: false,
                digits,
                scale,
            },
            at,
        ))
    }
}

/// Characters a person or page may write for the same separator or sign:
/// any no-break or plain space, a straight or curly apostrophe, any minus.
fn same_symbol(left: char, right: char) -> bool {
    let kind = |c: char| match c {
        ' ' | NBSP | NARROW | '\u{2009}' => ' ',
        '\'' | '’' => '\'',
        '-' | '−' | '\u{2010}' | '\u{2011}' => '-',
        other => other,
    };
    kind(left) == kind(right)
}
fn digit_value(ch: char, zero: char) -> Option<u8> {
    ch.to_digit(10).map(|d| d as u8).or_else(|| {
        [zero, '٠', '۰', '०', '০', '၀', '๐', '０']
            .iter()
            .find_map(|zero| (ch as u32).checked_sub(*zero as u32).filter(|d| *d < 10))
            .map(|d| d as u8)
    })
}

/// A pattern's halves, each as prefix, number part and suffix. A quoted
/// apostrophe becomes U+0001, so affixes can be unquoted later.
fn split_pattern(text: &str) -> Vec<(String, String, String)> {
    let mut halves = vec![(String::new(), String::new(), String::new())];
    let (mut quoted, mut phase) = (false, 0);
    let mut chars = text.chars().peekable();
    while let Some(mut ch) = chars.next() {
        let mut literal = quoted;
        if ch == '\'' {
            if chars.peek() == Some(&'\'') {
                chars.next();
                ch = '\u{1}';
                literal = true;
            } else {
                quoted = !quoted;
                literal = true;
            }
        }
        if !literal && ch == ';' {
            halves.push(Default::default());
            phase = 0;
            continue;
        }
        let half = halves.last_mut().expect("one half");
        let numeric =
            !literal && (matches!(ch, '#' | '0' | ',' | '.') || (ch == 'E' && phase == 1));
        if numeric && phase < 2 {
            phase = 1;
            half.1.push(ch);
        } else if phase == 0 {
            half.0.push(ch);
        } else {
            phase = 2;
            half.2.push(ch);
        }
    }
    halves
}

// MARK: Decimal digits

impl Digits {
    fn integer(value: &BigInt) -> Self {
        let text = value.to_string();
        Digits {
            negative: text.starts_with('-'),
            digits: text
                .bytes()
                .filter(u8::is_ascii_digit)
                .map(|b| b - b'0')
                .collect(),
            scale: 0,
        }
    }
    /// The whole and fraction digits.
    fn split(mut self) -> (Vec<u8>, Vec<u8>) {
        if self.scale < 0 {
            let zeros = usize::try_from(-self.scale)
                .unwrap_or(0)
                .min(MOST_DIGITS * 100);
            self.digits.extend(std::iter::repeat_n(0, zeros));
            self.scale = 0;
        }
        let scale = self.scale as usize;
        if self.digits.len() < scale {
            let zeros = scale - self.digits.len();
            self.digits.splice(0..0, std::iter::repeat_n(0, zeros));
        }
        let fraction = self.digits.split_off(self.digits.len() - scale);
        (self.digits, fraction)
    }
    fn trimmed(mut self) -> Self {
        let zeros = self.digits.iter().take_while(|d| **d == 0).count();
        self.digits
            .drain(..zeros.min(self.digits.len().saturating_sub(1)));
        self
    }
    fn value(&self) -> BigInt {
        let text: String = self.digits.iter().map(|d| char::from(b'0' + d)).collect();
        let value: BigInt = text.parse().unwrap_or_default();
        if self.negative {
            -value
        } else {
            value
        }
    }
    fn times(self, factor: i64) -> Self {
        let negative = self.negative;
        let mut result = Digits::integer(&(self.value() * factor));
        result.scale = self.scale;
        result.negative = negative != (factor < 0);
        result
    }
    fn over(self, factor: i64) -> Self {
        match factor {
            100 => Digits {
                scale: self.scale + 2,
                ..self
            },
            1000 => Digits {
                scale: self.scale + 3,
                ..self
            },
            1 | 0 => self,
            _ => match self.double() / factor as f64 {
                value if value.is_finite() => digits_of(value),
                _ => self,
            },
        }
    }
    fn double(&self) -> f64 {
        let digits: String = self.digits.iter().map(|d| char::from(b'0' + d)).collect();
        let sign = if self.negative { "-" } else { "" };
        format!("{sign}{digits}e{}", -self.scale)
            .parse()
            .unwrap_or(f64::NAN)
    }
    /// A `long` when the number is whole and fits, as `parse` returns.
    fn long(&self) -> Option<i64> {
        if self.negative && self.digits.iter().all(|d| *d == 0) {
            return None; // "-0" is the double -0.0.
        }
        if self.scale < -20 {
            return None;
        }
        let (whole, fraction) = self.clone().split();
        if fraction.iter().any(|d| *d != 0) {
            return None;
        }
        i64::try_from(
            Digits {
                negative: self.negative,
                digits: whole,
                scale: 0,
            }
            .value(),
        )
        .ok()
    }
    /// Rounds to at most `places` fraction digits with Java's `RoundingMode`.
    fn round(self, places: i64, mode: i32) -> Result<Self, ()> {
        if self.scale <= places {
            return Ok(self);
        }
        let negative = self.negative;
        let (whole, mut fraction) = self.split();
        let rest = fraction.split_off(places as usize);
        let mut kept = whole;
        kept.extend(fraction);
        let first = rest.first().copied().unwrap_or(0);
        let more = rest.iter().skip(1).any(|d| *d != 0);
        let exact = first == 0 && !more;
        let half = (first, more) == (5, false);
        let above = first > 5 || (first == 5 && more);
        let odd = kept.last().is_some_and(|d| d % 2 == 1);
        let up = match mode {
            0 => !exact,
            1 => false,
            2 => !exact && !negative,
            3 => !exact && negative,
            4 => above || half,
            5 => above,
            7 if !exact => return Err(()),
            7 => false,
            _ => above || (half && odd),
        };
        if up {
            let mut index = kept.len();
            loop {
                if index == 0 {
                    kept.insert(0, 1);
                    break;
                }
                index -= 1;
                if kept[index] == 9 {
                    kept[index] = 0;
                } else {
                    kept[index] += 1;
                    break;
                }
            }
        }
        Ok(Digits {
            negative,
            digits: kept,
            scale: places,
        })
    }
}

fn digits_of(value: f64) -> Digits {
    // Rust prints a double's shortest exact-round-trip digits, never an exponent.
    let text = format!("{}", value.abs());
    let scale = text
        .split_once('.')
        .map_or(0, |(_, fraction)| fraction.len());
    Digits {
        negative: value.is_sign_negative(),
        digits: text
            .bytes()
            .filter(u8::is_ascii_digit)
            .map(|b| b - b'0')
            .collect(),
        scale: scale as i64,
    }
}
fn double(value: f64) -> Number {
    if value.is_nan() {
        Number::NaN
    } else if value.is_infinite() {
        Number::Infinite(value < 0.0)
    } else {
        Number::Finite(digits_of(value))
    }
}

// MARK: Objects

fn style(vm: &mut Vm, value: JValue) -> Result<Style, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Str(text)) => {
            serde_json::from_str(&text).map_err(|_| iae(vm, "Expected DecimalFormat"))
        }
        _ => Err(npe(vm)),
    }
}
fn save<T: Serialize>(vm: &mut Vm, object: JValue, value: &T) -> Result<(), NatErr> {
    if object.is_null_ref() {
        return Err(npe(vm));
    }
    let text = serde_json::to_string(value).expect("plain settings");
    vm.arena.objects[object.as_obj() as usize].native = Some(Native::Str(text));
    Ok(())
}
fn create<T: Serialize>(vm: &mut Vm, class: &str, value: &T) -> R {
    charge(vm, 64)?;
    let text = serde_json::to_string(value).expect("plain settings");
    vm.alloc_native(class, Native::Str(text))
        .map_err(NatErr::Fatal)
}
fn symbols(vm: &mut Vm, value: JValue) -> Result<Symbols, NatErr> {
    match vm.payload_of(value) {
        Some(Native::Str(text)) => {
            serde_json::from_str(&text).map_err(|_| iae(vm, "Expected DecimalFormatSymbols"))
        }
        _ => Err(npe(vm)),
    }
}
fn text(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    let text = vm.str_of_jvalue(value).ok_or_else(|| npe(vm))?;
    if text.len() > MOST_TEXT {
        return Err(NatErr::Fatal(JvmError::BudgetExceeded));
    }
    charge(vm, text.len())?;
    Ok(text)
}

fn factory(
    vm: &mut Vm,
    args: &[JValue],
    pattern: impl Fn(&str, &str, &str) -> String,
) -> Result<Style, NatErr> {
    let (language, country) = locale(vm, args)?;
    let base = grouping_pattern(&language, &country);
    let pattern = pattern(&language, &country, base);
    Style::pattern(&pattern, symbols_for(&language, &country)).map_err(|e| iae(vm, &e))
}
fn number_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let style = factory(vm, args, |_, _, base| format!("{base}.###"))?;
    create(vm, DECIMAL, &style)
}
fn integer_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let mut style = factory(vm, args, |_, _, base| base.to_owned())?;
    style.integer_only = true;
    create(vm, DECIMAL, &style)
}
fn percent_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let style = factory(vm, args, |language, _, base| {
        percent_pattern(language, base)
    })?;
    create(vm, DECIMAL, &style)
}
fn currency_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let style = factory(vm, args, currency_pattern)?;
    create(vm, DECIMAL, &style)
}
fn decimal_init(vm: &mut Vm, args: &[JValue]) -> R {
    let symbols = match args.get(2) {
        Some(value) => symbols(vm, *value)?,
        None => {
            let (language, country) = super::locale_compat::default_language_and_country();
            symbols_for(&language, &country)
        }
    };
    let pattern = match args.get(1) {
        Some(pattern) => text(vm, *pattern)?,
        None => "#,##0.###".into(),
    };
    let style = Style::pattern(&pattern, symbols).map_err(|e| iae(vm, &e))?;
    save(vm, args[0], &style)?;
    Ok(JValue::Null)
}
fn copy(vm: &mut Vm, args: &[JValue]) -> R {
    let style = style(vm, args[0])?;
    create(vm, DECIMAL, &style)
}
fn equals(vm: &mut Vm, args: &[JValue]) -> R {
    let left = vm.payload_of(args[0]);
    let right = vm.payload_of(args[1]);
    Ok(JValue::Int(i32::from(
        matches!((left, right), (Some(Native::Str(a)), Some(Native::Str(b))) if a == b),
    )))
}
fn hash(vm: &mut Vm, args: &[JValue]) -> R {
    let Some(Native::Str(text)) = vm.payload_of(args[0]) else {
        return Err(npe(vm));
    };
    Ok(JValue::Int(text.bytes().fold(7_i32, |h, b| {
        h.wrapping_mul(31).wrapping_add(i32::from(b))
    })))
}

// MARK: Formatting

fn write(vm: &mut Vm, style: &Style, number: Number) -> R {
    charge(vm, 32)?;
    match style.format(number) {
        Ok(text) => Ok(vm.alloc_string(&text)),
        Err(()) => Err(NatErr::Throw(vm.throwable_of(
            "Ljava/lang/ArithmeticException;",
            "Rounding needed with the rounding mode being set to RoundingMode.UNNECESSARY",
        ))),
    }
}
fn format_double(vm: &mut Vm, args: &[JValue]) -> R {
    let style = style(vm, args[0])?;
    let JValue::Double(value) = args[1] else {
        return Err(iae(vm, "Expected double"));
    };
    write(vm, &style, double(value))
}
fn format_long(vm: &mut Vm, args: &[JValue]) -> R {
    let style = style(vm, args[0])?;
    let value = match args[1] {
        JValue::Long(value) => value,
        JValue::Int(value) => i64::from(value),
        _ => return Err(iae(vm, "Expected long")),
    };
    write(vm, &style, Number::Finite(Digits::integer(&value.into())))
}
/// `Format.format(Object)`: any `Number`, as Java's DecimalFormat takes it.
fn format_object(vm: &mut Vm, args: &[JValue]) -> R {
    let style = style(vm, args[0])?;
    let whole = |value: i64| Number::Finite(Digits::integer(&value.into()));
    let number = match vm.payload_of(args[1]) {
        Some(Native::ByteBox(v)) => whole(i64::from(v)),
        Some(Native::ShortBox(v)) => whole(i64::from(v)),
        Some(Native::IntBox(v) | Native::AtomicInt(v)) => whole(i64::from(v)),
        Some(Native::LongBox(v)) => whole(v),
        Some(Native::FloatBox(v)) => double(f64::from(v)),
        Some(Native::DoubleBox(v)) => double(v),
        Some(Native::BigInt(v)) => Number::Finite(Digits::integer(&v)),
        Some(Native::BigDecimal { unscaled, scale }) => {
            let mut digits = Digits::integer(&unscaled);
            digits.scale = i64::from(scale);
            Number::Finite(digits)
        }
        _ => return Err(iae(vm, "Cannot format given Object as a Number")),
    };
    write(vm, &style, number)
}

// MARK: Parsing

fn parsed(vm: &mut Vm, style: &Style, number: Number) -> R {
    let value = match number {
        Number::Finite(number) if style.big => Native::BigDecimal {
            unscaled: number.value(),
            scale: number.scale as i32,
        },
        Number::Finite(number) => match number.long() {
            Some(value) => Native::LongBox(value),
            None => Native::DoubleBox(number.double()),
        },
        Number::Infinite(negative) => Native::DoubleBox(if negative {
            f64::NEG_INFINITY
        } else {
            f64::INFINITY
        }),
        Number::NaN => Native::DoubleBox(f64::NAN),
    };
    let class = match value {
        Native::BigDecimal { .. } => "Ljava/math/BigDecimal;",
        Native::LongBox(_) => "Ljava/lang/Long;",
        _ => "Ljava/lang/Double;",
    };
    vm.alloc_native(class, value).map_err(NatErr::Fatal)
}
/// `parse(String)`: reads a number at the start, and throws when there is none.
fn parse(vm: &mut Vm, args: &[JValue]) -> R {
    let style = style(vm, args[0])?;
    let source = text(vm, args[1])?;
    let chars: Vec<char> = source.chars().collect();
    match style.parse(&chars, 0) {
        Ok((number, _)) => parsed(vm, &style, number),
        Err(at) => {
            let error = vm.throwable_of(PARSE_ERROR, format!("Unparseable number: \"{source}\""));
            vm.arena.objects[error as usize].fields = vec![JValue::Int(at as i32)];
            Err(NatErr::Throw(error))
        }
    }
}
/// `parse(String, ParsePosition)`: null when nothing reads, with the position's
/// index left alone and its error index set. Java counts UTF-16 units.
fn parse_at(vm: &mut Vm, args: &[JValue]) -> R {
    let style = style(vm, args[0])?;
    let source = text(vm, args[1])?;
    let Some(Native::ParsePosition(start)) = vm.payload_of(args[2]) else {
        return Err(npe(vm));
    };
    let chars: Vec<char> = source.chars().collect();
    let mut units = 0;
    let mut first = chars.len() + usize::from(start < 0);
    for (index, ch) in chars.iter().enumerate() {
        if units >= start {
            first = first.min(index);
            break;
        }
        units += ch.len_utf16() as i32;
    }
    let unit = |index: usize| {
        chars[..index.min(chars.len())]
            .iter()
            .map(|c| c.len_utf16() as i32)
            .sum::<i32>()
    };
    if start < 0 || first >= chars.len() {
        set_error_index(vm, &[args[2], JValue::Int(start)])?;
        return Ok(JValue::Null);
    }
    match style.parse(&chars, first) {
        Ok((number, end)) => {
            let end = unit(end);
            vm.arena.objects[args[2].as_obj() as usize].native = Some(Native::ParsePosition(end));
            parsed(vm, &style, number)
        }
        Err(at) => {
            let at = unit(at);
            set_error_index(vm, &[args[2], JValue::Int(at)])?;
            Ok(JValue::Null)
        }
    }
}
fn set_error_index(vm: &mut Vm, args: &[JValue]) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    vm.arena.objects[args[0].as_obj() as usize].fields = vec![args[1]];
    Ok(JValue::Null)
}
fn stored_index(vm: &mut Vm, args: &[JValue], fallback: i32) -> R {
    if args[0].is_null_ref() {
        return Err(npe(vm));
    }
    let object = &vm.arena.objects[args[0].as_obj() as usize];
    Ok(object
        .fields
        .first()
        .copied()
        .unwrap_or(JValue::Int(fallback)))
}
fn get_error_index(vm: &mut Vm, args: &[JValue]) -> R {
    stored_index(vm, args, -1)
}
fn get_error_offset(vm: &mut Vm, args: &[JValue]) -> R {
    stored_index(vm, args, 0)
}
fn parse_exception_init(vm: &mut Vm, args: &[JValue]) -> R {
    let message = vm.str_of_jvalue(args[1]);
    let created = vm.throwable_of(PARSE_ERROR, message.unwrap_or_default());
    let native = vm.arena.objects[created as usize].native.clone();
    let object = &mut vm.arena.objects[args[0].as_obj() as usize];
    object.native = native;
    object.fields = vec![args[2]];
    Ok(JValue::Null)
}

// MARK: Settings

fn change(vm: &mut Vm, args: &[JValue], edit: impl FnOnce(&mut Style)) -> R {
    let mut value = style(vm, args[0])?;
    edit(&mut value);
    save(vm, args[0], &value)?;
    Ok(JValue::Null)
}
fn count(args: &[JValue]) -> usize {
    match args[1] {
        JValue::Int(value) => usize::try_from(value).unwrap_or(0),
        _ => 0,
    }
}
fn flag(args: &[JValue]) -> bool {
    matches!(args[1], JValue::Int(value) if value != 0)
}
fn int(value: usize) -> R {
    Ok(JValue::Int(i32::try_from(value).unwrap_or(i32::MAX)))
}
fn set_max_fraction(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| {
        s.max_fraction = count(args);
        s.min_fraction = s.min_fraction.min(s.max_fraction);
    })
}
fn set_min_fraction(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| {
        s.min_fraction = count(args);
        s.max_fraction = s.max_fraction.max(s.min_fraction);
    })
}
fn set_max_integer(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| {
        s.max_integer = count(args);
        s.min_integer = s.min_integer.min(s.max_integer);
    })
}
fn set_min_integer(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| {
        s.min_integer = count(args);
        s.max_integer = s.max_integer.max(s.min_integer);
    })
}
fn get_max_fraction(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.max_fraction)
}
fn get_min_fraction(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.min_fraction)
}
fn get_max_integer(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.max_integer)
}
fn get_min_integer(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.min_integer)
}
fn set_grouping(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| s.grouping = flag(args))
}
fn is_grouping(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.grouping.into())
}
fn set_group_size(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| {
        s.group_size = count(args);
        s.second_group = s.group_size;
    })
}
fn get_group_size(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.group_size)
}
fn set_integer_only(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| s.integer_only = flag(args))
}
fn is_integer_only(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.integer_only.into())
}
fn set_big(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| s.big = flag(args))
}
fn is_big(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.big.into())
}
fn set_always_point(vm: &mut Vm, args: &[JValue]) -> R {
    change(vm, args, |s| s.always_point = flag(args))
}
fn is_always_point(vm: &mut Vm, args: &[JValue]) -> R {
    int(style(vm, args[0])?.always_point.into())
}
fn set_multiplier(vm: &mut Vm, args: &[JValue]) -> R {
    let JValue::Int(value) = args[1] else {
        return Err(iae(vm, "Expected int"));
    };
    change(vm, args, |s| s.multiplier = value.into())
}
fn get_multiplier(vm: &mut Vm, args: &[JValue]) -> R {
    Ok(JValue::Int(style(vm, args[0])?.multiplier as i32))
}
fn set_rounding(vm: &mut Vm, args: &[JValue]) -> R {
    let ordinal = match vm.payload_of(args[1]) {
        Some(Native::Enum { ordinal, .. }) => ordinal,
        _ => return Err(npe(vm)),
    };
    change(vm, args, |s| s.rounding = ordinal)
}
fn get_rounding(vm: &mut Vm, args: &[JValue]) -> R {
    let ordinal = style(vm, args[0])?.rounding;
    let names = [
        "UP",
        "DOWN",
        "CEILING",
        "FLOOR",
        "HALF_UP",
        "HALF_DOWN",
        "HALF_EVEN",
        "UNNECESSARY",
    ];
    let name = names.get(ordinal as usize).copied().unwrap_or("HALF_EVEN");
    let field = dexvm::vm::FieldRef {
        class_desc: vm.intern(MODE),
        name: vm.intern(name),
        ty: vm.intern(MODE),
    };
    vm.static_field_get(field).map_err(NatErr::Fatal)
}
fn apply_pattern(vm: &mut Vm, args: &[JValue]) -> R {
    let old = style(vm, args[0])?;
    let pattern = text(vm, args[1])?;
    let mut new = Style::pattern(&pattern, old.symbols).map_err(|e| iae(vm, &e))?;
    (new.integer_only, new.big, new.rounding) = (old.integer_only, old.big, old.rounding);
    save(vm, args[0], &new)?;
    Ok(JValue::Null)
}
fn to_pattern(vm: &mut Vm, args: &[JValue]) -> R {
    let pattern = style(vm, args[0])?.to_pattern().replace('\u{1}', "''");
    Ok(vm.alloc_string(&pattern))
}
/// An affix set directly is literal text, not a pattern.
fn literal(vm: &mut Vm, value: JValue) -> Result<String, NatErr> {
    let text = text(vm, value)?;
    Ok(if text.is_empty() {
        text
    } else {
        format!("'{}'", text.replace('\'', "\u{1}"))
    })
}
fn set_positive_prefix(vm: &mut Vm, args: &[JValue]) -> R {
    let text = literal(vm, args[1])?;
    change(vm, args, |s| s.prefix = text)
}
fn set_positive_suffix(vm: &mut Vm, args: &[JValue]) -> R {
    let text = literal(vm, args[1])?;
    change(vm, args, |s| s.suffix = text)
}
fn set_negative_prefix(vm: &mut Vm, args: &[JValue]) -> R {
    let text = literal(vm, args[1])?;
    change(vm, args, |s| {
        let suffix = s.negative.take().map_or_else(|| s.suffix.clone(), |n| n.1);
        s.negative = Some((text, suffix));
    })
}
fn set_negative_suffix(vm: &mut Vm, args: &[JValue]) -> R {
    let text = literal(vm, args[1])?;
    change(vm, args, |s| {
        let prefix = s
            .negative
            .take()
            .map_or_else(|| format!("-{}", s.prefix), |n| n.0);
        s.negative = Some((prefix, text));
    })
}
fn get_symbols(vm: &mut Vm, args: &[JValue]) -> R {
    let symbols = style(vm, args[0])?.symbols;
    create(vm, SYMBOLS, &symbols)
}
fn set_symbols(vm: &mut Vm, args: &[JValue]) -> R {
    let symbols = symbols(vm, args[1])?;
    change(vm, args, |s| s.symbols = symbols)
}

// MARK: DecimalFormatSymbols

fn symbols_instance(vm: &mut Vm, args: &[JValue]) -> R {
    let (language, country) = locale(vm, args)?;
    create(vm, SYMBOLS, &symbols_for(&language, &country))
}
fn symbols_init(vm: &mut Vm, args: &[JValue]) -> R {
    let (language, country) = locale(vm, &args[1..])?;
    save(vm, args[0], &symbols_for(&language, &country))?;
    Ok(JValue::Null)
}
macro_rules! symbol_char {
    ($get:ident, $set:ident, $field:ident) => {
        fn $get(vm: &mut Vm, args: &[JValue]) -> R {
            Ok(JValue::Int(symbols(vm, args[0])?.$field as i32))
        }
        fn $set(vm: &mut Vm, args: &[JValue]) -> R {
            let mut value = symbols(vm, args[0])?;
            if let JValue::Int(code) = args[1] {
                value.$field = char::from_u32(code as u32).unwrap_or(value.$field);
            }
            save(vm, args[0], &value)?;
            Ok(JValue::Null)
        }
    };
}
symbol_char!(get_decimal, set_decimal, decimal);
symbol_char!(get_group, set_group, group);
symbol_char!(get_percent, set_percent, percent);
symbol_char!(get_zero, set_zero, zero);
fn get_minus(vm: &mut Vm, args: &[JValue]) -> R {
    // One char, without the direction mark some locales put before it.
    let minus = symbols(vm, args[0])?.minus.chars().last().unwrap_or('-');
    Ok(JValue::Int(minus as i32))
}
fn set_minus(vm: &mut Vm, args: &[JValue]) -> R {
    let mut value = symbols(vm, args[0])?;
    if let JValue::Int(code) = args[1] {
        value.minus = char::from_u32(code as u32).unwrap_or('-').to_string();
    }
    save(vm, args[0], &value)?;
    Ok(JValue::Null)
}
macro_rules! symbol_text {
    ($get:ident, $set:ident, $field:ident) => {
        fn $get(vm: &mut Vm, args: &[JValue]) -> R {
            let text = symbols(vm, args[0])?.$field;
            Ok(vm.alloc_string(&text))
        }
        fn $set(vm: &mut Vm, args: &[JValue]) -> R {
            let mut value = symbols(vm, args[0])?;
            value.$field = text(vm, args[1])?;
            save(vm, args[0], &value)?;
            Ok(JValue::Null)
        }
    };
}
symbol_text!(get_infinity, set_infinity, infinity);
symbol_text!(get_nan, set_nan, nan);
symbol_text!(get_currency, set_currency, currency);

// MARK: Registration

fn register(
    vm: &mut Vm,
    class: &'static str,
    instance: bool,
    entries: &[(&'static str, &'static str, NativeFn)],
) -> Result<(), JvmError> {
    for (name, sig, f) in entries {
        vm.register_native(NativeEntry {
            class,
            name,
            sig,
            instance,
            f: *f,
        })?;
    }
    Ok(())
}

pub(super) fn install(vm: &mut Vm) -> Result<(), JvmError> {
    // NumberFormat's own methods, on both classes: code may name either.
    for class in [NUMBER, DECIMAL] {
        register(
            vm,
            class,
            true,
            &[
                ("format", "(D)Ljava/lang/String;", format_double),
                ("format", "(J)Ljava/lang/String;", format_long),
                (
                    "format",
                    "(Ljava/lang/Object;)Ljava/lang/String;",
                    format_object,
                ),
                ("parse", "(Ljava/lang/String;)Ljava/lang/Number;", parse),
                (
                    "parse",
                    "(Ljava/lang/String;Ljava/text/ParsePosition;)Ljava/lang/Number;",
                    parse_at,
                ),
                (
                    "parseObject",
                    "(Ljava/lang/String;)Ljava/lang/Object;",
                    parse,
                ),
                (
                    "parseObject",
                    "(Ljava/lang/String;Ljava/text/ParsePosition;)Ljava/lang/Object;",
                    parse_at,
                ),
                ("setMaximumFractionDigits", "(I)V", set_max_fraction),
                ("setMinimumFractionDigits", "(I)V", set_min_fraction),
                ("setMaximumIntegerDigits", "(I)V", set_max_integer),
                ("setMinimumIntegerDigits", "(I)V", set_min_integer),
                ("getMaximumFractionDigits", "()I", get_max_fraction),
                ("getMinimumFractionDigits", "()I", get_min_fraction),
                ("getMaximumIntegerDigits", "()I", get_max_integer),
                ("getMinimumIntegerDigits", "()I", get_min_integer),
                ("setGroupingUsed", "(Z)V", set_grouping),
                ("isGroupingUsed", "()Z", is_grouping),
                ("setParseIntegerOnly", "(Z)V", set_integer_only),
                ("isParseIntegerOnly", "()Z", is_integer_only),
                (
                    "setRoundingMode",
                    "(Ljava/math/RoundingMode;)V",
                    set_rounding,
                ),
                (
                    "getRoundingMode",
                    "()Ljava/math/RoundingMode;",
                    get_rounding,
                ),
                ("clone", "()Ljava/lang/Object;", copy),
                ("equals", "(Ljava/lang/Object;)Z", equals),
                ("hashCode", "()I", hash),
            ],
        )?;
        register(
            vm,
            class,
            false,
            &[
                (
                    "getInstance",
                    "()Ljava/text/NumberFormat;",
                    number_instance as NativeFn,
                ),
                (
                    "getInstance",
                    "(Ljava/util/Locale;)Ljava/text/NumberFormat;",
                    number_instance,
                ),
                (
                    "getNumberInstance",
                    "()Ljava/text/NumberFormat;",
                    number_instance,
                ),
                (
                    "getNumberInstance",
                    "(Ljava/util/Locale;)Ljava/text/NumberFormat;",
                    number_instance,
                ),
                (
                    "getIntegerInstance",
                    "()Ljava/text/NumberFormat;",
                    integer_instance,
                ),
                (
                    "getIntegerInstance",
                    "(Ljava/util/Locale;)Ljava/text/NumberFormat;",
                    integer_instance,
                ),
                (
                    "getPercentInstance",
                    "()Ljava/text/NumberFormat;",
                    percent_instance,
                ),
                (
                    "getPercentInstance",
                    "(Ljava/util/Locale;)Ljava/text/NumberFormat;",
                    percent_instance,
                ),
                (
                    "getCurrencyInstance",
                    "()Ljava/text/NumberFormat;",
                    currency_instance,
                ),
                (
                    "getCurrencyInstance",
                    "(Ljava/util/Locale;)Ljava/text/NumberFormat;",
                    currency_instance,
                ),
            ],
        )?;
    }
    register(
        vm,
        DECIMAL,
        true,
        &[
            ("<init>", "()V", decimal_init as NativeFn),
            ("<init>", "(Ljava/lang/String;)V", decimal_init),
            (
                "<init>",
                "(Ljava/lang/String;Ljava/text/DecimalFormatSymbols;)V",
                decimal_init,
            ),
            ("applyPattern", "(Ljava/lang/String;)V", apply_pattern),
            ("toPattern", "()Ljava/lang/String;", to_pattern),
            ("setGroupingSize", "(I)V", set_group_size),
            ("getGroupingSize", "()I", get_group_size),
            ("setMultiplier", "(I)V", set_multiplier),
            ("getMultiplier", "()I", get_multiplier),
            ("setParseBigDecimal", "(Z)V", set_big),
            ("isParseBigDecimal", "()Z", is_big),
            ("setDecimalSeparatorAlwaysShown", "(Z)V", set_always_point),
            ("isDecimalSeparatorAlwaysShown", "()Z", is_always_point),
            (
                "setPositivePrefix",
                "(Ljava/lang/String;)V",
                set_positive_prefix,
            ),
            (
                "setPositiveSuffix",
                "(Ljava/lang/String;)V",
                set_positive_suffix,
            ),
            (
                "setNegativePrefix",
                "(Ljava/lang/String;)V",
                set_negative_prefix,
            ),
            (
                "setNegativeSuffix",
                "(Ljava/lang/String;)V",
                set_negative_suffix,
            ),
            (
                "getDecimalFormatSymbols",
                "()Ljava/text/DecimalFormatSymbols;",
                get_symbols,
            ),
            (
                "setDecimalFormatSymbols",
                "(Ljava/text/DecimalFormatSymbols;)V",
                set_symbols,
            ),
        ],
    )?;
    register(
        vm,
        SYMBOLS,
        true,
        &[
            ("<init>", "()V", symbols_init as NativeFn),
            ("<init>", "(Ljava/util/Locale;)V", symbols_init),
            ("getDecimalSeparator", "()C", get_decimal),
            ("setDecimalSeparator", "(C)V", set_decimal),
            ("getGroupingSeparator", "()C", get_group),
            ("setGroupingSeparator", "(C)V", set_group),
            ("getMinusSign", "()C", get_minus),
            ("setMinusSign", "(C)V", set_minus),
            ("getPercent", "()C", get_percent),
            ("setPercent", "(C)V", set_percent),
            ("getZeroDigit", "()C", get_zero),
            ("setZeroDigit", "(C)V", set_zero),
            ("getInfinity", "()Ljava/lang/String;", get_infinity),
            ("setInfinity", "(Ljava/lang/String;)V", set_infinity),
            ("getNaN", "()Ljava/lang/String;", get_nan),
            ("setNaN", "(Ljava/lang/String;)V", set_nan),
            ("getCurrencySymbol", "()Ljava/lang/String;", get_currency),
            ("setCurrencySymbol", "(Ljava/lang/String;)V", set_currency),
            ("equals", "(Ljava/lang/Object;)Z", equals),
            ("hashCode", "()I", hash),
        ],
    )?;
    register(
        vm,
        SYMBOLS,
        false,
        &[
            (
                "getInstance",
                "()Ljava/text/DecimalFormatSymbols;",
                symbols_instance as NativeFn,
            ),
            (
                "getInstance",
                "(Ljava/util/Locale;)Ljava/text/DecimalFormatSymbols;",
                symbols_instance,
            ),
        ],
    )?;
    register(
        vm,
        POSITION,
        true,
        &[
            ("getErrorIndex", "()I", get_error_index as NativeFn),
            ("setErrorIndex", "(I)V", set_error_index),
        ],
    )?;
    register(
        vm,
        PARSE_ERROR,
        true,
        &[
            (
                "<init>",
                "(Ljava/lang/String;I)V",
                parse_exception_init as NativeFn,
            ),
            ("getErrorOffset", "()I", get_error_offset),
        ],
    )?;
    // DecimalFormat → NumberFormat → Format, so casts and calls through any of
    // the three reach the same object. ParseException is a checked Exception.
    for (class, parent) in [
        (NUMBER, FORMAT),
        (DECIMAL, NUMBER),
        (PARSE_ERROR, "Ljava/lang/Exception;"),
    ] {
        let id = vm.ensure_class_by_desc(class)?;
        let parent = vm.ensure_class_by_desc(parent)?;
        vm.classes[id as usize].superclass = Some(parent);
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn vm() -> Vm {
        let mut vm = Vm::new(vec![], Box::new(std::io::sink())).unwrap();
        super::super::java_math_compat::install(&mut vm).unwrap();
        super::super::locale_compat::install(&mut vm).unwrap();
        install(&mut vm).unwrap();
        vm
    }
    fn style(pattern: &str, language: &str, country: &str) -> Style {
        Style::pattern(pattern, symbols_for(language, country)).unwrap()
    }
    fn show(pattern: &str, value: f64) -> String {
        style(pattern, "en", "US").format(double(value)).unwrap()
    }
    fn call(vm: &mut Vm, class: &str, name: &str, sig: &str, args: &[JValue]) -> R {
        let key = (vm.intern(class), vm.intern(name), vm.intern(sig));
        let f = *vm
            .natives
            .get(&key)
            .unwrap_or_else(|| panic!("{class}{name}{sig}"));
        f(vm, args)
    }
    fn locale(vm: &mut Vm, language: &str, country: &str) -> JValue {
        let class = vm.ensure_class_by_desc("Ljava/util/Locale;").unwrap();
        let object = JValue::Obj(vm.alloc_instance(class).unwrap());
        let (language, country) = (vm.alloc_string(language), vm.alloc_string(country));
        let sig = "(Ljava/lang/String;Ljava/lang/String;)V";
        call(
            vm,
            "Ljava/util/Locale;",
            "<init>",
            sig,
            &[object, language, country],
        )
        .unwrap();
        object
    }
    fn instance(vm: &mut Vm, name: &str, language: &str, country: &str) -> JValue {
        let locale = locale(vm, language, country);
        let sig = "(Ljava/util/Locale;)Ljava/text/NumberFormat;";
        call(vm, NUMBER, name, sig, &[locale]).unwrap()
    }
    fn written(vm: &mut Vm, format: JValue, value: JValue) -> String {
        let sig = match value {
            JValue::Double(_) => "(D)Ljava/lang/String;",
            JValue::Long(_) => "(J)Ljava/lang/String;",
            _ => "(Ljava/lang/Object;)Ljava/lang/String;",
        };
        // Through the object, as a package's `invoke-virtual` does.
        let text = vm
            .invoke_virtual_args(format, "format", sig, vec![value])
            .unwrap();
        vm.str_of_jvalue(text).unwrap()
    }
    fn read(vm: &mut Vm, format: JValue, text: &str) -> Option<Native> {
        let text = vm.alloc_string(text);
        match parse(vm, &[format, text]) {
            Ok(value) => vm.payload_of(value),
            Err(NatErr::Throw(_)) => None,
            Err(NatErr::Fatal(error)) => panic!("{error}"),
        }
    }

    #[test]
    fn integers_use_each_locales_separators_and_digits() {
        let mut vm = vm();
        for (language, country, expected) in [
            ("en", "US", "1,234,567"),
            ("en", "IN", "12,34,567"),
            ("de", "DE", "1.234.567"),
            ("de", "CH", "1’234’567"),
            ("es", "ES", "1.234.567"),
            ("es", "MX", "1,234,567"),
            ("fr", "FR", "1\u{202f}234\u{202f}567"),
            ("fr", "CA", "1\u{a0}234\u{a0}567"),
            ("pt", "BR", "1.234.567"),
            ("pt", "PT", "1\u{a0}234\u{a0}567"),
            ("ru", "RU", "1\u{a0}234\u{a0}567"),
            ("ja", "JP", "1,234,567"),
            ("hi", "IN", "12,34,567"),
            ("ar", "EG", "١٬٢٣٤٬٥٦٧"),
            ("ar", "AE", "1,234,567"),
            ("fa", "IR", "۱٬۲۳۴٬۵۶۷"),
            ("", "", "1,234,567"),
        ] {
            let format = instance(&mut vm, "getIntegerInstance", language, country);
            let text = written(&mut vm, format, JValue::Long(1_234_567));
            assert_eq!(text, expected, "{language}_{country}");
        }
    }

    #[test]
    fn the_device_locale_is_the_default() {
        let mut vm = vm();
        super::super::locale_compat::set_default("de_DE");
        let sig = "()Ljava/text/NumberFormat;";
        let format = call(&mut vm, NUMBER, "getInstance", sig, &[]).unwrap();
        let text = written(&mut vm, format, JValue::Double(1234.5));
        super::super::locale_compat::set_default("en_US");
        assert_eq!(text, "1.234,5");
    }

    #[test]
    fn percent_and_currency_follow_the_locale() {
        let mut vm = vm();
        for (name, language, country, value, expected) in [
            ("getPercentInstance", "en", "US", 0.256, "26%"),
            ("getPercentInstance", "de", "DE", 0.256, "26\u{a0}%"),
            ("getPercentInstance", "tr", "TR", 0.256, "%26"),
            ("getCurrencyInstance", "en", "US", 1234.5, "$1,234.50"),
            ("getCurrencyInstance", "en", "US", -3.0, "-$3.00"),
            ("getCurrencyInstance", "de", "DE", 1234.5, "1.234,50\u{a0}€"),
            ("getCurrencyInstance", "ja", "JP", 1234.0, "￥1,234"),
            (
                "getCurrencyInstance",
                "pt",
                "BR",
                1234.5,
                "R$\u{a0}1.234,50",
            ),
        ] {
            let format = instance(&mut vm, name, language, country);
            let text = written(&mut vm, format, JValue::Double(value));
            assert_eq!(text, expected, "{name} {language}_{country}");
        }
    }

    #[test]
    fn patterns_format_as_java_does() {
        for (pattern, value, expected) in [
            ("#,##0.00", 1234.5, "1,234.50"),
            ("0.##", 3.0, "3"),
            ("0.##", std::f64::consts::PI, "3.14"),
            ("#,##0.###", -1_234_567.891, "-1,234,567.891"),
            ("#.##", 0.5, ".5"),
            ("#", 0.0, "0"),
            ("000", 7.0, "007"),
            ("0.0", 0.25, "0.2"),
            ("0.0", 0.35, "0.4"),
            ("0.#", 9.96, "10"),
            ("0.0%", 0.1234, "12.3%"),
            ("'#'0", 5.0, "#5"),
            ("0 'o''clock'", 5.0, "5 o'clock"),
            ("0;(0)", -5.0, "(5)"),
            ("0.###E0", 12345.0, "1.234E4"),
            ("00.0E0", 0.00012, "12.0E-5"),
            ("##0.##E0", 12345.0, "12.3E3"),
            ("0.0E0", 9.99, "1.0E1"),
            ("0.0E0", 0.0, "0.0E0"),
            ("#,##0", 1e15, "1,000,000,000,000,000"),
            ("0.0", f64::NEG_INFINITY, "-∞"),
            ("0.0", f64::NAN, "NaN"),
        ] {
            assert_eq!(show(pattern, value), expected, "{pattern} {value}");
        }
        for pattern in ["0#", "0.#0", "#,", "0E", "0;0;0"] {
            assert!(
                Style::pattern(pattern, Symbols::default()).is_err(),
                "{pattern}"
            );
        }
    }

    #[test]
    fn every_rounding_mode_matches_java() {
        // UP, DOWN, CEILING, FLOOR, HALF_UP, HALF_DOWN, HALF_EVEN.
        for (value, expected) in [
            (2.5, ["3", "2", "3", "2", "3", "2", "2"]),
            (-2.5, ["-3", "-2", "-2", "-3", "-3", "-2", "-2"]),
            (1.1, ["2", "1", "2", "1", "1", "1", "1"]),
            (1.6, ["2", "1", "2", "1", "2", "2", "2"]),
        ] {
            for (mode, expected) in expected.into_iter().enumerate() {
                let mut style = style("0", "en", "US");
                style.rounding = mode as i32;
                assert_eq!(
                    style.format(double(value)).unwrap(),
                    expected,
                    "{value} {mode}"
                );
            }
        }
        let mut exact = style("0", "en", "US");
        exact.rounding = 7;
        assert!(exact.format(double(1.5)).is_err());
        assert_eq!(exact.format(double(2.0)).unwrap(), "2");
    }

    #[test]
    fn to_pattern_writes_the_pattern_back() {
        for pattern in [
            "#,##0.00",
            "#,##0.###",
            "#,##,##0",
            "#0.##",
            "#,##0%",
            "0.###E0",
            "#0;(#0)",
        ] {
            assert_eq!(style(pattern, "en", "US").to_pattern(), pattern);
        }
    }

    #[test]
    fn parsing_is_locale_aware() {
        let mut vm = vm();
        for (language, country, text, expected) in [
            ("en", "US", "1,234.5", 1234.5),
            ("en", "US", "12abc", 12.0),
            ("en", "US", "-7", -7.0),
            ("en", "US", "1.5E3", 1500.0),
            ("de", "DE", "1.234,5", 1234.5),
            ("fr", "FR", "1\u{202f}234,5", 1234.5),
            ("fr", "FR", "1 234,5", 1234.5),
            ("sv", "SE", "-1\u{a0}234,5", -1234.5),
            ("ar", "EG", "١٬٢٣٤٫٥", 1234.5),
            ("de", "CH", "1'234.5", 1234.5),
        ] {
            let format = instance(&mut vm, "getInstance", language, country);
            let value = match read(&mut vm, format, text) {
                Some(Native::LongBox(value)) => value as f64,
                Some(Native::DoubleBox(value)) => value,
                _ => panic!("{language}_{country} {text}"),
            };
            assert_eq!(value, expected, "{language}_{country} {text}");
        }
        let format = instance(&mut vm, "getInstance", "en", "US");
        for text in ["", "abc", ",5", " 5"] {
            assert!(read(&mut vm, format, text).is_none(), "{text:?}");
        }
        // Whole numbers are Longs, everything else (and -0) a Double.
        assert!(matches!(
            read(&mut vm, format, "12.0"),
            Some(Native::LongBox(12))
        ));
        assert!(matches!(
            read(&mut vm, format, "9223372036854775807"),
            Some(Native::LongBox(i64::MAX))
        ));
        assert!(matches!(
            read(&mut vm, format, "9223372036854775808"),
            Some(Native::DoubleBox(_))
        ));
        assert!(
            matches!(read(&mut vm, format, "-0"), Some(Native::DoubleBox(v)) if v.is_sign_negative())
        );
        let percent = instance(&mut vm, "getPercentInstance", "en", "US");
        assert!(matches!(read(&mut vm, percent, "25%"), Some(Native::DoubleBox(v)) if v == 0.25));
        assert!(read(&mut vm, percent, "25").is_none());
        let whole = instance(&mut vm, "getIntegerInstance", "en", "US");
        assert!(matches!(
            read(&mut vm, whole, "12.9"),
            Some(Native::LongBox(12))
        ));
        call(
            &mut vm,
            DECIMAL,
            "setParseBigDecimal",
            "(Z)V",
            &[format, JValue::Int(1)],
        )
        .unwrap();
        assert!(matches!(read(&mut vm, format, "1.50"),
            Some(Native::BigDecimal { unscaled, scale: 2 }) if unscaled == BigInt::from(150)));
    }

    #[test]
    fn parse_position_moves_only_when_a_number_reads() {
        let mut vm = vm();
        let format = instance(&mut vm, "getInstance", "en", "US");
        let sig = "(Ljava/lang/String;Ljava/text/ParsePosition;)Ljava/lang/Number;";
        // The emoji is two UTF-16 units, as Java counts.
        let text = vm.alloc_string("⭐😀1,234 votes");
        let at = |vm: &mut Vm, index: i32| {
            vm.alloc_native(POSITION, Native::ParsePosition(index))
                .unwrap()
        };
        let good = at(&mut vm, 3);
        let value = call(&mut vm, NUMBER, "parse", sig, &[format, text, good]).unwrap();
        assert!(matches!(vm.payload_of(value), Some(Native::LongBox(1234))));
        assert!(matches!(
            vm.payload_of(good),
            Some(Native::ParsePosition(8))
        ));
        let error =
            |vm: &mut Vm, at: JValue| call(vm, POSITION, "getErrorIndex", "()I", &[at]).unwrap();
        assert_eq!(error(&mut vm, good), JValue::Int(-1));
        for start in [0, 9, 14, 99] {
            let bad = at(&mut vm, start);
            let value = call(&mut vm, NUMBER, "parse", sig, &[format, text, bad]).unwrap();
            assert!(value.is_null_ref(), "{start}");
            assert!(matches!(vm.payload_of(bad), Some(Native::ParsePosition(i)) if i == start));
            assert_eq!(error(&mut vm, bad), JValue::Int(start));
        }
    }

    #[test]
    fn settings_symbols_and_boxed_numbers_reach_the_output() {
        let mut vm = vm();
        let class = vm.ensure_class_by_desc(DECIMAL).unwrap();
        let format = JValue::Obj(vm.alloc_instance(class).unwrap());
        let pattern = vm.alloc_string("#,###");
        call(
            &mut vm,
            DECIMAL,
            "<init>",
            "(Ljava/lang/String;)V",
            &[format, pattern],
        )
        .unwrap();
        for (native, class, expected) in [
            (
                Native::IntBox(1_234_567),
                "Ljava/lang/Integer;",
                "1,234,567",
            ),
            (Native::DoubleBox(1234.5), "Ljava/lang/Double;", "1,234"),
            (
                Native::BigInt(BigInt::from(10).pow(20)),
                "Ljava/math/BigInteger;",
                "100,000,000,000,000,000,000",
            ),
        ] {
            let boxed = vm.alloc_native(class, native).unwrap();
            assert_eq!(written(&mut vm, format, boxed), expected);
        }
        let word = vm.alloc_string("x");
        assert!(format_object(&mut vm, &[format, word]).is_err());
        assert!(format_object(&mut vm, &[format, JValue::Null]).is_err());

        call(
            &mut vm,
            NUMBER,
            "setMinimumFractionDigits",
            "(I)V",
            &[format, JValue::Int(2)],
        )
        .unwrap();
        call(
            &mut vm,
            NUMBER,
            "setGroupingUsed",
            "(Z)V",
            &[format, JValue::Int(0)],
        )
        .unwrap();
        assert_eq!(written(&mut vm, format, JValue::Double(1234.5)), "1234.50");
        let symbols = call(
            &mut vm,
            DECIMAL,
            "getDecimalFormatSymbols",
            "()Ljava/text/DecimalFormatSymbols;",
            &[format],
        )
        .unwrap();
        call(
            &mut vm,
            SYMBOLS,
            "setDecimalSeparator",
            "(C)V",
            &[symbols, JValue::Int(',' as i32)],
        )
        .unwrap();
        // The formatter's own symbols change only when they are set back.
        assert_eq!(written(&mut vm, format, JValue::Double(1234.5)), "1234.50");
        call(
            &mut vm,
            DECIMAL,
            "setDecimalFormatSymbols",
            "(Ljava/text/DecimalFormatSymbols;)V",
            &[format, symbols],
        )
        .unwrap();
        assert_eq!(written(&mut vm, format, JValue::Double(1234.5)), "1234,50");
        // A copy keeps the settings and is its own object.
        let copied = call(&mut vm, NUMBER, "clone", "()Ljava/lang/Object;", &[format]).unwrap();
        call(
            &mut vm,
            NUMBER,
            "setMaximumFractionDigits",
            "(I)V",
            &[copied, JValue::Int(0)],
        )
        .unwrap();
        assert_eq!(written(&mut vm, copied, JValue::Double(1234.0)), "1234");
        assert_eq!(written(&mut vm, format, JValue::Double(1234.0)), "1234,00");
    }

    #[test]
    fn an_unreadable_number_throws_a_parse_exception() {
        let mut vm = vm();
        let format = instance(&mut vm, "getInstance", "en", "US");
        let text = vm.alloc_string("none");
        let Err(NatErr::Throw(error)) = parse(&mut vm, &[format, text]) else {
            panic!("expected an exception");
        };
        let class = vm.arena.objects[error as usize].class;
        assert_eq!(
            vm.str_of(vm.classes[class as usize].descriptor),
            PARSE_ERROR
        );
        let parent = vm.classes[class as usize].superclass.unwrap();
        assert_eq!(
            vm.str_of(vm.classes[parent as usize].descriptor),
            "Ljava/lang/Exception;"
        );
    }
}
