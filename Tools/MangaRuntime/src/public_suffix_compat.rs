//! `HttpUrl.topPrivateDomain()` from the Public Suffix List, as OkHttp
//! answers it: the registrable domain ("atsu.moe" for "cdn.atsu.moe",
//! "example.co.uk" for "www.example.co.uk"), or null for an IP address or a
//! host that is itself a public suffix. The interpreter only dropped "www.",
//! so Atsumaru, which sets `Sec-Fetch-Site` from it, called its own image
//! host cross-site and Cloudflare refused every cover and page.
use std::collections::HashSet;
use std::sync::OnceLock;

use dexvm::vm::error::JvmError;
use dexvm::vm::object::Native;
use dexvm::vm::{NatErr, NativeEntry, Vm};
use dexvm::JValue;

/// The list as published (support/public_suffix_list.dat, MPL 2.0), ICANN
/// and private sections, as OkHttp bundles it.
const LIST: &str = include_str!("../support/public_suffix_list.dat");

struct Rules {
    exact: HashSet<&'static str>,
    /// `*.ck` is kept as "ck": any one label under it is a suffix.
    wildcard: HashSet<&'static str>,
    /// `!www.ck` is kept as "www.ck": registrable despite a wildcard.
    exception: HashSet<&'static str>,
}

fn rules() -> &'static Rules {
    static RULES: OnceLock<Rules> = OnceLock::new();
    RULES.get_or_init(|| {
        let mut rules = Rules {
            exact: HashSet::new(),
            wildcard: HashSet::new(),
            exception: HashSet::new(),
        };
        for line in LIST.lines() {
            // A rule is the first word of a line; comments start with //.
            let Some(rule) = line.split_whitespace().next() else {
                continue;
            };
            if rule.starts_with("//") {
                continue;
            }
            if let Some(rest) = rule.strip_prefix('!') {
                rules.exception.insert(rest);
            } else if let Some(rest) = rule.strip_prefix("*.") {
                rules.wildcard.insert(rest);
            } else {
                rules.exact.insert(rule);
            }
        }
        rules
    })
}

fn is_ip_address(host: &str) -> bool {
    host.contains(':')
        || host.starts_with('[')
        || (host.split('.').count() == 4
            && host
                .split('.')
                .all(|part| !part.is_empty() && part.bytes().all(|b| b.is_ascii_digit())))
}

/// The effective top-level domain plus one label, per the list's algorithm
/// (exceptions first, then the longest matching rule, else the last label).
pub(crate) fn registrable_domain(host: &str) -> Option<String> {
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    if host.is_empty() || is_ip_address(&host) {
        return None;
    }
    let labels: Vec<&str> = host.split('.').collect();
    if labels.iter().any(|label| label.is_empty()) {
        return None;
    }
    let rules = rules();
    let count = labels.len();
    let suffix = (0..count)
        .find_map(|start| {
            rules
                .exception
                .contains(labels[start..].join(".").as_str())
                .then_some(count - start - 1)
        })
        .or_else(|| {
            (0..count)
                .filter(|&start| {
                    let candidate = labels[start..].join(".");
                    rules.exact.contains(candidate.as_str())
                        || (start + 1 < count
                            && rules
                                .wildcard
                                .contains(labels[start + 1..].join(".").as_str()))
                })
                .map(|start| count - start)
                .max()
        })
        .unwrap_or(1);
    (count > suffix).then(|| labels[count - suffix - 1..].join("."))
}

/// The host of an OkHttp URL as the interpreter stores it.
fn host_of(url: &str) -> Option<String> {
    let start = url.find("://")? + 3;
    let end = url[start..]
        .find(['/', '?', '#'])
        .map_or(url.len(), |i| start + i);
    let authority = &url[start..end];
    let authority = authority
        .rsplit_once('@')
        .map_or(authority, |(_, host)| host);
    if let Some(rest) = authority.strip_prefix('[') {
        return rest.split_once(']').map(|(ip, _)| ip.to_string());
    }
    Some(authority.split(':').next().unwrap_or_default().to_string())
}

fn top_private_domain(vm: &mut Vm, args: &[JValue]) -> Result<JValue, NatErr> {
    let url = match vm.payload_of(args[0]) {
        Some(Native::HttpUrl(url)) => url,
        _ => return Err(NatErr::Throw(vm.err_npe())),
    };
    Ok(
        match host_of(&url).and_then(|host| registrable_domain(&host)) {
            Some(domain) => vm.alloc_string(&domain),
            None => JValue::Null,
        },
    )
}

pub fn install(vm: &mut Vm) -> Result<(), JvmError> {
    vm.register_native(NativeEntry {
        class: "Lokhttp3/HttpUrl;",
        name: "topPrivateDomain",
        sig: "()Ljava/lang/String;",
        instance: true,
        f: top_private_domain,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn registrable_domains_follow_the_public_suffix_list() {
        for (host, expected) in [
            ("cdn.atsu.moe", Some("atsu.moe")),
            ("atsu.moe", Some("atsu.moe")),
            ("www.example.co.uk", Some("example.co.uk")),
            ("example.co.uk", Some("example.co.uk")),
            ("co.uk", None),
            ("moe", None),
            ("localhost", None),
            ("user.github.io", Some("user.github.io")),
            ("a.b.user.github.io", Some("user.github.io")),
            ("github.io", None),
            // Wildcard and exception rules: *.ck and !www.ck.
            ("foo.bar.ck", Some("foo.bar.ck")),
            ("bar.ck", None),
            ("www.ck", Some("www.ck")),
            ("a.www.ck", Some("www.ck")),
            ("CDN.Atsu.Moe.", Some("atsu.moe")),
            ("192.168.1.1", None),
            ("::1", None),
            ("", None),
        ] {
            assert_eq!(registrable_domain(host).as_deref(), expected, "{host}");
        }
    }

    #[test]
    fn hosts_come_from_the_authority_without_credentials_or_port() {
        assert_eq!(
            host_of("https://cdn.atsu.moe/static/a.avif").as_deref(),
            Some("cdn.atsu.moe")
        );
        assert_eq!(
            host_of("https://u:p@site.example.com:8443/x?y#z").as_deref(),
            Some("site.example.com")
        );
        assert_eq!(
            host_of("http://[2001:db8::1]:80/").as_deref(),
            Some("2001:db8::1")
        );
        assert_eq!(
            host_of("https://example.com").as_deref(),
            Some("example.com")
        );
    }
}
