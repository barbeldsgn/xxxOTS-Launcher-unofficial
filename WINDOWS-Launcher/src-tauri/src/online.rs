use crate::updater::read_response_bytes_bounded;
use reqwest::Client;
use serde::Deserialize;
use std::time::Duration;

const LANDING_STATUS_URL: &str = "https://xxxots.pl/landing-status.php";
const LONG_ONLINE_HTML_URL: &str = "https://xxxots.pl/online";
const ULTRA_ONLINE_HTML_URL: &str = "https://ultra.xxxots.pl/online";
const REQUEST_TIMEOUT: Duration = Duration::from_secs(4);
const MAX_ONLINE_JSON_BYTES: u64 = 256 * 1024;
const MAX_ONLINE_HTML_BYTES: u64 = 2 * 1024 * 1024;

fn online_user_agent() -> String {
    format!(
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) XXXOTS-Launcher/{}",
        crate::LAUNCHER_VERSION
    )
}
const MAX_SANE_PLAYERS: u32 = 50_000;

#[derive(Debug, Deserialize)]
struct LandingServerEntry {
    #[serde(default)]
    online: bool,
    #[serde(default)]
    players: Option<u32>,
}

#[derive(Debug, Deserialize)]
struct LandingStatusResponse {
    #[serde(default)]
    xxx: Option<LandingServerEntry>,
    #[serde(default)]
    ultra: Option<LandingServerEntry>,
}

fn map_landing_entry(entry: Option<LandingServerEntry>) -> Option<u32> {
    let e = entry?;
    if !e.online {
        return Some(0);
    }
    let count = e.players?;
    if count <= MAX_SANE_PLAYERS {
        Some(count)
    } else {
        None
    }
}

async fn fetch_landing_json(http: &Client) -> (Option<u32>, Option<u32>) {
    let ts = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let url = format!("{}?_t={}", LANDING_STATUS_URL, ts);
    let resp = match http
        .get(&url)
        .timeout(REQUEST_TIMEOUT)
        .header(reqwest::header::USER_AGENT, online_user_agent())
        .header(reqwest::header::CACHE_CONTROL, "no-cache")
        .header(reqwest::header::PRAGMA, "no-cache")
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r,
        _ => return (None, None),
    };

    let bytes = match read_response_bytes_bounded(resp, MAX_ONLINE_JSON_BYTES, "landing-status.php")
        .await
    {
        Ok(b) => b,
        Err(_) => return (None, None),
    };
    let body = String::from_utf8_lossy(&bytes);

    parse_landing_status_json(&body)
}

pub fn parse_landing_status_json(body: &str) -> (Option<u32>, Option<u32>) {
    match serde_json::from_str::<LandingStatusResponse>(body) {
        Ok(parsed) => (
            map_landing_entry(parsed.xxx),
            map_landing_entry(parsed.ultra),
        ),
        Err(_) => (None, None),
    }
}

async fn fetch_html_fallback(http: &Client, url: &str) -> Option<u32> {
    let resp = http
        .get(url)
        .timeout(REQUEST_TIMEOUT)
        .header(reqwest::header::USER_AGENT, online_user_agent())
        .header(reqwest::header::CACHE_CONTROL, "no-cache")
        .send()
        .await
        .ok()?;
    if !resp.status().is_success() {
        return None;
    }
    let bytes = read_response_bytes_bounded(resp, MAX_ONLINE_HTML_BYTES, "online HTML")
        .await
        .ok()?;
    let body = String::from_utf8_lossy(&bytes);
    parse_online_count_from_html(&body)
}

fn extract_first_number_within(slice: &str, max_scan_bytes: usize) -> Option<u32> {
    let limit = slice.len().min(max_scan_bytes);
    let bytes = &slice.as_bytes()[..limit];
    let mut i = 0usize;
    let mut in_tag = false;

    while i < bytes.len() {
        let b = bytes[i];
        if b == b'<' {
            in_tag = true;
            i += 1;
            continue;
        }
        if b == b'>' {
            in_tag = false;
            i += 1;
            continue;
        }
        if !in_tag && b.is_ascii_digit() {
            let start = i;
            while i < bytes.len() && bytes[i].is_ascii_digit() {
                i += 1;
            }
            if let Ok(num_str) = std::str::from_utf8(&bytes[start..i]) {
                if let Ok(val) = num_str.parse::<u32>() {
                    if val <= MAX_SANE_PLAYERS {
                        return Some(val);
                    }
                }
            }
            return None;
        }
        i += 1;
    }
    None
}

pub fn parse_online_count_from_html(html: &str) -> Option<u32> {
    let lower = html.to_ascii_lowercase();

    // 1. Primary XXXOTS website widget: <span class="players-count">157</span>
    let primary_markers = ["players-count\"", "players-count'"];
    for marker in primary_markers {
        if let Some(idx) = lower.find(marker) {
            let after = &lower[idx + marker.len()..];
            if let Some(gt) = after.find('>') {
                if let Some(val) = extract_first_number_within(&after[gt + 1..], 24) {
                    return Some(val);
                }
            }
        }
    }

    // 2. Resilient text / attribute patterns used across AAC / OT websites
    let secondary_markers = [
        "players online",
        "graczy online",
        "players_online",
        "online:",
    ];
    for marker in secondary_markers {
        let mut search_from = 0usize;
        while let Some(rel) = lower[search_from..].find(marker) {
            let after_idx = search_from + rel + marker.len();
            if let Some(val) = extract_first_number_within(&lower[after_idx..], 64) {
                return Some(val);
            }
            search_from = after_idx;
        }
    }

    // 3. Explicit offline status indicator
    if lower.contains("is-offline")
        || lower.contains("server offline")
        || lower.contains("serwer offline")
    {
        return Some(0);
    }

    None
}

pub async fn fetch_all_online_counts(http: &Client) -> (Option<u32>, Option<u32>) {
    let (mut long_count, mut ultra_count) = fetch_landing_json(http).await;

    if long_count.is_none() || ultra_count.is_none() {
        let long_fut = async {
            if long_count.is_none() {
                fetch_html_fallback(http, LONG_ONLINE_HTML_URL).await
            } else {
                long_count
            }
        };
        let ultra_fut = async {
            if ultra_count.is_none() {
                fetch_html_fallback(http, ULTRA_ONLINE_HTML_URL).await
            } else {
                ultra_count
            }
        };
        let (l, u) = tokio::join!(long_fut, ultra_fut);
        long_count = l;
        ultra_count = u;
    }

    (long_count, ultra_count)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_landing_status_json() {
        let sample = r#"{"updated":1797961121,"xxx":{"online":true,"players":157},"ultra":{"online":true,"players":62}}"#;
        assert_eq!(parse_landing_status_json(sample), (Some(157), Some(62)));
    }

    #[test]
    fn parses_offline_landing_status_json() {
        let sample = r#"{"updated":1797961121,"xxx":{"online":false,"players":0},"ultra":{"online":true,"players":0}}"#;
        assert_eq!(parse_landing_status_json(sample), (Some(0), Some(0)));
    }

    #[test]
    fn parses_players_count_span_html() {
        let html = r#"<div class="compact-status-chip is-online"><span class="players-count">342</span></div>"#;
        assert_eq!(parse_online_count_from_html(html), Some(342));
    }

    #[test]
    fn parses_generic_online_html_and_offline() {
        assert_eq!(
            parse_online_count_from_html("<p>Players Online: <b>88</b></p>"),
            Some(88)
        );
        assert_eq!(
            parse_online_count_from_html("<div class=\"status is-offline\">Offline</div>"),
            Some(0)
        );
        assert_eq!(parse_online_count_from_html("<html>empty</html>"), None);
    }
}
