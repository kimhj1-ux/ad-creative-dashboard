const express = require('express');
const https   = require('https');
const path    = require('path');

const app  = express();
const PORT = process.env.PORT || 3000;

// ── 미들웨어 ───────────────────────────────────────────────
app.use(express.json({ limit: '10mb' }));

// 정적 파일 (index.html, 이미지 등) 서빙
app.use(express.static(path.join(__dirname)));

// ── Anthropic API 프록시 ───────────────────────────────────
app.post('/api/proxy', (req, res) => {
  const apiKey = req.headers['x-api-key'];

  if (!apiKey) {
    return res.status(400).json({
      error: { message: 'X-Api-Key 헤더가 없습니다. 브라우저에서 API 키를 입력해주세요.' }
    });
  }

  const body = JSON.stringify(req.body);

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
    // Anthropic 응답 상태 코드를 그대로 전달
    res.status(proxyRes.statusCode);
    res.setHeader('Content-Type', 'application/json; charset=utf-8');
    proxyRes.pipe(res); // 스트림 그대로 전달
  });

  proxyReq.on('error', (err) => {
    console.error('[Proxy] Anthropic 연결 오류:', err.message);
    if (!res.headersSent) {
      res.status(502).json({ error: { message: `Anthropic 연결 실패: ${err.message}` } });
    }
  });

  proxyReq.write(body);
  proxyReq.end();
});

// ── 서버 시작 ─────────────────────────────────────────────
app.listen(PORT, () => {
  console.log('');
  console.log('✅ 광고 크리에이티브 성과 분석 대시보드');
  console.log(`   → http://localhost:${PORT}`);
  console.log('');
  console.log('   Anthropic API 프록시: POST /api/proxy');
  console.log('   종료: Ctrl + C');
  console.log('');
});
