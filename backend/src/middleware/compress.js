import zlib from 'zlib';

const MIN_GZIP_BYTES = 1024;

/**
 * Zero-dependency HTTP gzip compression middleware for JSON responses >= 1 KB.
 * Never intercepts PDF streams, images, or already-encoded payloads.
 */
export function gzipJsonMiddleware(req, res, next) {
  const acceptEncoding = String(req.headers['accept-encoding'] || '');
  if (!acceptEncoding.includes('gzip')) {
    return next();
  }

  const origJson = res.json.bind(res);

  res.json = (body) => {
    if (body === undefined || res.headersSent || res.getHeader?.('Content-Encoding')) {
      return origJson(body);
    }

    let payload;
    try {
      payload = Buffer.from(JSON.stringify(body), 'utf8');
    } catch {
      return origJson(body);
    }

    if (payload.length < MIN_GZIP_BYTES) {
      return origJson(body);
    }

    zlib.gzip(payload, (err, gz) => {
      if (err || res.headersSent) {
        return origJson(body);
      }
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.setHeader('Content-Encoding', 'gzip');
      res.setHeader('Vary', 'Accept-Encoding');
      res.setHeader('Content-Length', String(gz.length));
      res.end(gz);
    });

    return res;
  };

  next();
}
