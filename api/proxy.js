// Vercel 서버리스 함수 — Anthropic API 프록시
// 브라우저 CORS 문제를 서버 사이드에서 우회합니다.
const https = require('https');

module.exports = async (req, res) => {
  // CORS 헤더 (Vercel 도메인에서의 접근 허용)
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, X-Api-Key');

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  if (req.method !== 'POST') {
    return res.status(405).json({ error: { message: 'Method Not Allowed' } });
  }

  const apiKey = req.headers['x-api-key'];
  if (!apiKey) {
    return res.status(400).json({
      error: { message: 'X-Api-Key 헤더가 없습니다.' }
    });
  }

  // req.body는 Vercel이 자동으로 파싱해 줌
  const body = JSON.stringify(req.body);

  return new Promise((resolve) => {
    const options = {
      hostname: 'api.anthropic.com',
      path:     '/v1/messages',
      method:   'POST',
      headers: {
        'Content-Type':      'application/json',
        'Content-Length':    Buffer.byteLength(body),
        'x-api-key':         apiKey,
        'anthropic-version': '2023-06-01',
      },
    };

    const proxyReq = https.request(options, (proxyRes) => {
      let data = '';
      proxyRes.on('data', chunk => { data += chunk; });
      proxyRes.on('end', () => {
        res.status(proxyRes.statusCode)
           .setHeader('Content-Type', 'application/json')
           .end(data);
        resolve();
      });
    });

    proxyReq.on('error', (err) => {
      console.error('[Proxy Error]', err.message);
      res.status(502).json({ error: { message: `Anthropic 연결 실패: ${err.message}` } });
      resolve();
    });

    proxyReq.write(body);
    proxyReq.end();
  });
};
