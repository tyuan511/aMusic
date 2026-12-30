//! Zero-dependency seekable HTTP/1.1 byte source (Range requests) for Symphonia.
//!
//! The Flutter side hands the engine `http://127.0.0.1:port/...` URLs served by
//! `just_audio`'s local proxy, which in turn pulls from the NetEase CDN, so only
//! plain HTTP is needed here. Uses a 64 KB `BufReader` for smooth read-ahead;
//! seeking drops the connection and lazily reopens it with `Range: bytes=pos-`.

use std::io::{self, BufRead, BufReader, Read, Seek, SeekFrom, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::sync::Mutex;
use std::time::Duration;

use symphonia::core::io::MediaSource;

const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const IO_TIMEOUT: Duration = Duration::from_secs(20);
const READ_BUF_BYTES: usize = 64 * 1024;
const MAX_REDIRECTS: usize = 5;

struct ChunkedReader<R: BufRead> {
    inner: R,
    remaining: usize,
    done: bool,
}

impl<R: BufRead> ChunkedReader<R> {
    fn new(inner: R) -> Self {
        Self {
            inner,
            remaining: 0,
            done: false,
        }
    }
}

impl<R: BufRead> Read for ChunkedReader<R> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if self.done || buf.is_empty() {
            return Ok(0);
        }
        while self.remaining == 0 {
            let mut line = String::new();
            let n = self.inner.read_line(&mut line)?;
            if n == 0 {
                self.done = true;
                return Ok(0);
            }
            let trimmed = line.trim();
            if trimmed.is_empty() {
                continue;
            }
            let hex = trimmed.split(';').next().unwrap_or("");
            let size = usize::from_str_radix(hex, 16)
                .map_err(|_| io::Error::other("invalid chunk size"))?;
            if size == 0 {
                self.done = true;
                return Ok(0);
            }
            self.remaining = size;
        }
        let want = buf.len().min(self.remaining);
        let n = self.inner.read(&mut buf[..want])?;
        if n == 0 {
            self.done = true;
            return Ok(0);
        }
        self.remaining -= n;
        if self.remaining == 0 {
            // Consume trailing CRLF after chunk payload.
            let mut crlf = [0u8; 2];
            let _ = self.inner.read_exact(&mut crlf);
        }
        Ok(n)
    }
}

type Body = Box<dyn Read + Send>;

pub struct HttpSource {
    url: String,
    len: Option<u64>,
    seekable: bool,
    pos: u64,
    body: Mutex<Option<Body>>,
}

struct ParsedUrl<'a> {
    host: &'a str,
    port: u16,
    authority: &'a str,
    path: &'a str,
}

fn parse_http_url(url: &str) -> io::Result<ParsedUrl<'_>> {
    let rest = url
        .strip_prefix("http://")
        .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "only http:// is supported"))?;
    let (authority, path) = match rest.find('/') {
        Some(i) => (&rest[..i], &rest[i..]),
        None => (rest, "/"),
    };
    if authority.is_empty() {
        return Err(io::Error::new(io::ErrorKind::InvalidInput, "missing host"));
    }
    let (host, port) = if let Some(after_bracket) = authority.strip_prefix('[') {
        let end = after_bracket
            .find(']')
            .ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "invalid ipv6 host"))?;
        let host = &after_bracket[..end];
        let port = match after_bracket[end + 1..].strip_prefix(':') {
            Some(p) => p
                .parse::<u16>()
                .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "invalid port"))?,
            None => 80,
        };
        (host, port)
    } else if let Some((h, p)) = authority.rsplit_once(':') {
        let port = p
            .parse::<u16>()
            .map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "invalid port"))?;
        (h, port)
    } else {
        (authority, 80)
    };
    Ok(ParsedUrl {
        host,
        port,
        authority,
        path,
    })
}

fn connect(host: &str, port: u16) -> io::Result<TcpStream> {
    let addrs = (host, port).to_socket_addrs()?;
    let mut last_err = None;
    for addr in addrs {
        match TcpStream::connect_timeout(&addr, CONNECT_TIMEOUT) {
            Ok(stream) => {
                let _ = stream.set_nodelay(true);
                let _ = stream.set_read_timeout(Some(IO_TIMEOUT));
                let _ = stream.set_write_timeout(Some(IO_TIMEOUT));
                return Ok(stream);
            }
            Err(e) => last_err = Some(e),
        }
    }
    Err(last_err.unwrap_or_else(|| io::Error::other("could not resolve host")))
}

impl HttpSource {
    pub fn open(url: &str) -> io::Result<Self> {
        let mut src = Self {
            url: url.to_string(),
            len: None,
            seekable: false,
            pos: 0,
            body: Mutex::new(None),
        };
        let (body, len, seekable, final_url) = src.request(0)?;
        src.url = final_url;
        src.len = len;
        src.seekable = seekable;
        *src.body.lock().unwrap() = Some(body);
        Ok(src)
    }

    /// Opens a connection at `pos`; returns the body, total length, whether
    /// the server honours ranges, and the final URL after redirects.
    fn request(&self, pos: u64) -> io::Result<(Body, Option<u64>, bool, String)> {
        let mut current = self.url.clone();
        for _ in 0..=MAX_REDIRECTS {
            let parsed = parse_http_url(&current)?;
            let mut stream = connect(parsed.host, parsed.port)?;
            let req = format!(
                "GET {} HTTP/1.1\r\nHost: {}\r\nRange: bytes={pos}-\r\nConnection: close\r\n\r\n",
                parsed.path, parsed.authority
            );
            stream.write_all(req.as_bytes())?;

            let mut reader = BufReader::with_capacity(READ_BUF_BYTES, stream);
            let mut status_line = String::new();
            if reader.read_line(&mut status_line)? == 0 {
                return Err(io::Error::new(
                    io::ErrorKind::UnexpectedEof,
                    "empty http response",
                ));
            }
            let status: u16 = status_line
                .split_whitespace()
                .nth(1)
                .and_then(|s| s.parse().ok())
                .ok_or_else(|| io::Error::other("malformed http status line"))?;

            let mut content_range: Option<String> = None;
            let mut content_length: Option<u64> = None;
            let mut location: Option<String> = None;
            let mut chunked = false;

            loop {
                let mut line = String::new();
                let n = reader.read_line(&mut line)?;
                if n == 0 || line == "\r\n" || line == "\n" {
                    break;
                }
                if let Some((k, v)) = line.split_once(':') {
                    let key = k.trim();
                    let val = v.trim();
                    if key.eq_ignore_ascii_case("content-range") {
                        content_range = Some(val.to_owned());
                    } else if key.eq_ignore_ascii_case("content-length") {
                        content_length = val.parse().ok();
                    } else if key.eq_ignore_ascii_case("location") {
                        location = Some(val.to_owned());
                    } else if key.eq_ignore_ascii_case("transfer-encoding")
                        && val.to_ascii_lowercase().contains("chunked")
                    {
                        chunked = true;
                    }
                }
            }

            if matches!(status, 301 | 302 | 303 | 307 | 308) {
                if let Some(loc) = location {
                    current = if loc.starts_with("http://") {
                        loc
                    } else if loc.starts_with('/') {
                        format!("http://{}{}", parsed.authority, loc)
                    } else {
                        return Err(io::Error::other(format!("unsupported redirect: {loc}")));
                    };
                    continue;
                }
            }

            let (len, seekable) = match status {
                206 => {
                    let total = content_range
                        .as_deref()
                        .and_then(|v| v.rsplit('/').next().and_then(|t| t.trim().parse().ok()));
                    (total, true)
                }
                200 => (content_length, false),
                416 => {
                    return Err(io::Error::new(
                        io::ErrorKind::UnexpectedEof,
                        "range not satisfiable",
                    ))
                }
                code => return Err(io::Error::other(format!("http status {code}"))),
            };
            if pos > 0 && status == 200 {
                return Err(io::Error::other("server ignored the range request"));
            }
            let body: Body = if chunked {
                Box::new(ChunkedReader::new(reader))
            } else {
                Box::new(reader)
            };
            return Ok((body, len, seekable, current));
        }
        Err(io::Error::other("too many redirects"))
    }
}

impl Read for HttpSource {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        if buf.is_empty() {
            return Ok(0);
        }
        if let Some(len) = self.len {
            if self.pos >= len {
                return Ok(0);
            }
        }
        if self.body.get_mut().unwrap().is_none() {
            let (body, _, _, _) = self.request(self.pos)?;
            *self.body.get_mut().unwrap() = Some(body);
        }
        let n = self.body.get_mut().unwrap().as_mut().unwrap().read(buf)?;
        self.pos += n as u64;
        Ok(n)
    }
}

impl Seek for HttpSource {
    fn seek(&mut self, to: SeekFrom) -> io::Result<u64> {
        let target = match to {
            SeekFrom::Start(p) => p as i128,
            SeekFrom::Current(d) => self.pos as i128 + d as i128,
            SeekFrom::End(d) => {
                let len = self.len.ok_or_else(|| io::Error::other("unknown length"))?;
                len as i128 + d as i128
            }
        };
        if target < 0 {
            return Err(io::Error::new(io::ErrorKind::InvalidInput, "negative seek"));
        }
        let target = target as u64;
        if target != self.pos {
            if !self.seekable {
                return Err(io::Error::other("source is not seekable"));
            }
            // Reopen lazily on the next read.
            *self.body.get_mut().unwrap() = None;
            self.pos = target;
        }
        Ok(self.pos)
    }
}

impl MediaSource for HttpSource {
    fn is_seekable(&self) -> bool {
        self.seekable && self.len.is_some()
    }

    fn byte_len(&self) -> Option<u64> {
        self.len
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use std::net::TcpListener;
    use std::thread;

    /// A tiny range-capable HTTP server for the tests.
    fn serve(data: Vec<u8>, ranges: bool) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { continue };
                let data = data.clone();
                thread::spawn(move || {
                    let mut buf = [0u8; 2048];
                    let n = stream.read(&mut buf).unwrap_or(0);
                    let req = String::from_utf8_lossy(&buf[..n]).to_string();
                    let start = req
                        .lines()
                        .find_map(|l| {
                            l.to_ascii_lowercase()
                                .strip_prefix("range: bytes=")
                                .map(str::to_owned)
                        })
                        .and_then(|r| {
                            r.trim_end_matches('-')
                                .split('-')
                                .next()
                                .and_then(|s| s.parse::<usize>().ok())
                        })
                        .unwrap_or(0);
                    let head = if ranges && start > 0
                        || ranges && req.to_lowercase().contains("range:")
                    {
                        format!(
                            "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes {start}-{}/{}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                            data.len() - 1,
                            data.len(),
                            data.len() - start
                        )
                    } else {
                        format!(
                            "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                            data.len()
                        )
                    };
                    let from = if ranges { start } else { 0 };
                    let _ = stream.write_all(head.as_bytes());
                    let _ = stream.write_all(&data[from..]);
                });
            }
        });
        format!("http://{addr}/track.bin")
    }

    #[test]
    fn reads_and_seeks_with_ranges() {
        let data: Vec<u8> = (0..50_000u32).map(|i| (i % 251) as u8).collect();
        let url = serve(data.clone(), true);
        let mut src = HttpSource::open(&url).unwrap();
        assert!(src.is_seekable());
        assert_eq!(src.byte_len(), Some(50_000));

        let mut head = [0u8; 100];
        src.read_exact(&mut head).unwrap();
        assert_eq!(&head[..], &data[..100]);

        src.seek(SeekFrom::Start(30_000)).unwrap();
        let mut mid = [0u8; 64];
        src.read_exact(&mut mid).unwrap();
        assert_eq!(&mid[..], &data[30_000..30_064]);

        src.seek(SeekFrom::End(-10)).unwrap();
        let mut tail = Vec::new();
        src.read_to_end(&mut tail).unwrap();
        assert_eq!(tail, &data[49_990..]);
        assert_eq!(src.read(&mut [0u8; 4]).unwrap(), 0);
    }

    #[test]
    fn server_without_ranges_is_not_seekable() {
        let data = vec![7u8; 4096];
        let url = serve(data, false);
        let mut src = HttpSource::open(&url).unwrap();
        assert!(!src.is_seekable());
        assert!(src.seek(SeekFrom::Start(100)).is_err());
        let mut all = Vec::new();
        src.read_to_end(&mut all).unwrap();
        assert_eq!(all.len(), 4096);
    }

    #[test]
    fn refused_connection_is_an_error() {
        assert!(HttpSource::open("http://127.0.0.1:1/nothing").is_err());
    }
}
