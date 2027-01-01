'use strict';

function encode(value) {
  return encodeURIComponent(String(value));
}

function serializeParams(params) {
  if (!params || typeof params !== 'object') return '';
  const parts = [];
  for (const key of Object.keys(params)) {
    const value = params[key];
    if (value === undefined || value === null) continue;
    if (Array.isArray(value)) {
      for (const item of value) {
        if (item === undefined || item === null) continue;
        parts.push(encode(key) + '=' + encode(item));
      }
      continue;
    }
    parts.push(encode(key) + '=' + encode(value));
  }
  return parts.join('&');
}

function bodyPayload(data) {
  if (data === undefined || data === null) return { kind: 'empty' };
  if (typeof Buffer !== 'undefined' && Buffer.isBuffer(data)) {
    return { kind: 'base64', value: data.toString('base64') };
  }
  if (data instanceof Uint8Array) {
    return { kind: 'base64', value: Buffer.from(data).toString('base64') };
  }
  if (typeof data === 'string') return { kind: 'text', value: data };
  return { kind: 'text', value: JSON.stringify(data), json: true };
}

function request(config) {
  const method = String(config.method || 'get').toUpperCase();
  const base = String(config.baseURL || '').replace(/\/$/, '');
  const path = String(config.url || '');
  let url = /^https?:\/\//i.test(path) ? path : base + (path.startsWith('/') ? path : '/' + path);
  const query = serializeParams(config.params);
  if (query) url += (url.includes('?') ? '&' : '?') + query;

  const headers = { Accept: 'application/json, text/plain, */*' };
  const source = config.headers || {};
  for (const key of Object.keys(source)) {
    const value = source[key];
    if (value === undefined || value === null) continue;
    headers[key] = String(value);
  }
  const body = bodyPayload(config.data);
  if (body.json && !Object.keys(headers).some((key) => key.toLowerCase() === 'content-type')) {
    headers['Content-Type'] = 'application/json;charset=utf-8';
  }

  return nativeRequest({
    method,
    url,
    headers,
    body,
    responseType: config.responseType || '',
  }).then((response) => {
    const ok = response.status >= 200 && response.status < 300;
    if (!ok) {
      const error = new Error('Request failed with status ' + response.status);
      error.response = response;
      throw error;
    }
    return response;
  });
}

function nativeRequest(payload) {
  return new Promise((resolve, reject) => {
    const bridge = globalThis.__kugouNativeRequest;
    if (typeof bridge !== 'function') {
      reject(new Error('native request bridge missing'));
      return;
    }
    bridge(JSON.stringify(payload), (error, resultJSON) => {
      if (error) {
        reject(new Error(String(error)));
        return;
      }
      try {
        const result = JSON.parse(resultJSON);
        const headers = result.headers || {};
        const bytes = Buffer.from(result.dataBase64 || '', 'base64');
        let data = bytes;
        if (payload.responseType !== 'arraybuffer') {
          const text = bytes.toString('utf8');
          try {
            data = JSON.parse(text);
          } catch (parseError) {
            data = text;
          }
        }
        resolve({ status: result.status, headers, data, config: payload });
      } catch (parseError) {
        reject(parseError);
      }
    });
  });
}

module.exports = request;
module.exports.default = request;
